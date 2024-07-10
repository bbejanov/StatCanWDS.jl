module WDS

"""
Access Statistics Canada data using Web Data Services

Web Data Services User Guide:
https://www.statcan.gc.ca/en/developers/wds/user-guide
"""
WDS

using Printf
using Dates

using HTTP
using JSON
using OrderedCollections


const api_base_url = "https://www150.statcan.gc.ca/t1/wds/rest/"
const default_headers = Dict{String,String}(
    "Content-Type" => "application/json;charset=utf8"
)

json_parse_body(x) = JSON.parse(String(copy(x.body)), dicttype=LittleDict, inttype=Int)
json_parse_body(x, key) = JSON.parse(String(copy(x.body)), dicttype=LittleDict, inttype=Int)[key]

function wds_call(endpoint, data=nothing, method="POST";
    base_url=api_base_url,
    headers=default_headers,
    debug_request=false
)
    url = @sprintf "%s/%s" base_url endpoint
    body = isa(data, Nothing) ? HTTP.nobody :
           isa(data, AbstractString) ? string(data) : JSON.json(data)
    try
        return HTTP.request(method, url, headers, body; status_exception=!debug_request)
    catch err
        if err isa HTTP.StatusError
            resp = err.response
            @error "$(json_parse_body(resp,"message"))"
        end
        rethrow()
    end
end


#####################################################################################


function parse_object(val, throw_err=true)
    if val["status"] == "SUCCESS"
        return _dict_to_namedtuple(val["object"])
    end
    throw_err && error(val["object"])
    return nothing
end

# convert strings in the dicts returned by the API to named tuples and the values to appropriate Julia types
_dict_to_namedtuple(_init::Function, d::AbstractDict) = (; (Symbol(k) => _init(Val(Symbol(k)), v) for (k, v) in d)...)
_dict_to_namedtuple(::Function, d) = d
_dict_to_namedtuple(d) = _dict_to_namedtuple(_init_field, d)

_init_field(::Val, v) = v
_init_field(::Val, v::AbstractDict) = _dict_to_namedtuple(v)
_init_field(::Val, v::AbstractArray) = map(_dict_to_namedtuple, v)
# times
const stc_date_fmt = Dates.DateFormat("yyyy-mm-dd")
_init_field(::Val{:releaseTime}, v) = Dates.DateTime(v, stc_datetime_fmt)
_init_field(::Val{:releaseTime}, ::Nothing) = nothing
# dates
const stc_datetime_fmt = Dates.DateFormat("yyyy-mm-ddTHH:MM:SS")
_init_field(::Val{:cubeStartDate}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:cubeEndDate}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:refPer}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:refPerRaw}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:refPerRaw}, ::Nothing) = nothing
_init_field(::Val{:refPer2}, v) = isempty(v) ? nothing : Dates.Date(v, stc_date_fmt)
_init_field(::Val{:refPerRaw2}, v) = isempty(v) ? nothing : Dates.Date(v, stc_date_fmt)
# integer values
_init_field(::Val{:archiveStatusCode}, v) = parse(Int, v)
_init_field(::Val{:productId}, v) = v isa Integer ? Int(v) : parse(Int, v)
# lists - keys are integer numbers, but they may be sparse, so we store them in LittleDict rather than Vector.
_init_field(::Val{:dimension}, vals::AbstractVector) = (
    LittleDict([val["dimensionPositionId"] for val in vals],
    [_dict_to_namedtuple(val) for val in vals]))
_init_field(::Val{:member}, vals::AbstractVector) = (
    LittleDict([val["memberId"] for val in vals],
    [_dict_to_namedtuple(val) for val in vals]))

_init_codesets(v::Val, x) = _init_field(v, x)
for c in (:frequency, :scalar, :uom, :symbol, :status, :survey,
    :subject, :classificationType, :securityLevel, :terminated, :wdsResponseStatus)
    c1 = c == :scalar ? :scalarFactorCode :
         c == :uom ? :memberUomCode :
         c == :terminated ? :codeId :
         c == :wdsResponseStatus ? :codeId :
         Symbol(c, "Code")
    @eval begin
        function _init_codesets(::Val{$(QuoteNode(c))}, vals::AbstractVector)
            nts = [_dict_to_namedtuple(_init_codesets, val) for val in vals]
            LittleDict([nt[$(QuoteNode(c1))] for nt in nts], nts)
        end
    end
end
_init_codesets(::Val{:symbolCode}, v) = parse(Int, v)
_init_codesets(::Val{:statusCode}, v) = parse(Int, v)
_init_codesets(::Val{:surveyCode}, v) = parse(Int, v)
_init_codesets(::Val{:subjectCode}, v) = parse(Int, v)


#####################################################################################


function getCubeMetadata(productIds...; debug_request=false, kwargs...)
    resp = wds_call("getCubeMetadata", [(; productId) for productId in productIds], "POST"; debug_request, kwargs...)
    debug_request && return resp
    return json_parse_body(resp)
end


function getFullTableDownloadCSV(productId, lang; debug_request=false, kwargs...)
    resp = wds_call("getFullTableDownloadCSV/$productId/$lang", nothing, "GET"; debug_request, kwargs...)
    debug_request && return resp
    return parse_object(json_parse_body(resp))
end


function getAllCubesListLite(; debug_request=false, kwargs...)
    resp = wds_call("getAllCubesListLite", nothing, "GET"; debug_request, kwargs...)
    debug_request && return resp
    return _dict_to_namedtuple.(json_parse_body(resp))
end

const global _allcubeslite = LittleDict(Int[], NamedTuple[])
function getallcubeslite()
    global _allcubeslite
    if isempty(_allcubeslite)
        for cl in  getAllCubesListLite()
            _allcubeslite[cl.productId] = cl
        end
    end
    return _allcubeslite
end

function getCodeSets(; debug_request=false, kwargs...)
    resp = wds_call("getCodeSets", nothing, "GET"; debug_request, kwargs...)
    debug_request && return resp
    val = json_parse_body(resp)
    obj = val["object"]
    val["status"] == "SUCCESS" || error(obj)
    # return obj
    return LittleDict(Symbol.(keys(obj)),
        [_init_codesets(Val(Symbol(k)), x) for (k, x) in obj])
end

const global _codesets = LittleDict{Symbol,LittleDict}()

"""
    getcodeset(which)

Return a dictionary with the codeset named in `which`. 
Refer to "getCodeSets" in
the StatCan WDS user guide at
https://www.statcan.gc.ca/en/developers/wds/user-guide for details.

For example, 
```
julia> freq_codes = getcodeset(:frequency)
julia> freq_codes[1]
(frequencyCode = 1, frequencyDescEn = "Daily", frequencyDescFr = "Quotidienne")
```

"""
function getcodeset(which)
    global _codesets
    if isempty(_codesets)
        merge!(_codesets, getCodeSets())
    end
    return get(_codesets, Symbol(which), nothing)
end


#####################################################################################


function parse_series(val)
    if val["status"] == "SUCCESS"
        return _dict_to_namedtuple(val["object"])
    end
    obj = _dict_to_namedtuple(val["object"])
    msg = "FAILED to download productId=$(obj.productId) coordinate=$(obj.coordinate)"
    status = obj.responseStatusCode
    rs = getcodeset(:wdsResponseStatus)[status]
    reason = @sprintf "%s | %s " rs.codeTextEn rs.codeTextFr
    @warn msg status reason
    return nothing
end


for ep in (:getDataFromCubePidCoordAndLatestNPeriods, :getDataFromVectorsAndLatestNPeriods)
    ep_str = string(ep)
    @eval begin
        function $ep(data; debug_request=false, kwargs...)
            resp = wds_call($ep_str, data, "POST"; debug_request, kwargs...)
            debug_request && return resp
            vals = json_parse_body(resp)
            return filter(!isnothing, map(parse_series, vals))
        end
    end
end


#####################################################################################


function getSeriesInfoFromVector(vectorIds...; debug_request=false, kwargs...)
    resp = wds_call("getSeriesInfoFromVector", [(; vectorId) for vectorId in vectorIds], "POST"; debug_request, kwargs...)
    debug_request && return resp
    return parse_object.(json_parse_body(resp))
end

function getSeriesInfoFromCubePidCoord(coords::NamedTuple{(:productId, :coordinate)}...; debug_request=false, kwargs...)
    resp = wds_call("getSeriesInfoFromCubePidCoord", [coords...], "POST"; debug_request, kwargs...)
    debug_request && return resp
    return parse_object.(json_parse_body(resp))
end


end # module WDS