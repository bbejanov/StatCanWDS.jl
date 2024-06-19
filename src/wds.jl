module WDS

"""
Access Statistics Canada data using Web Data Services

Web Data Services User Guide:
https://www.statcan.gc.ca/en/developers/wds/user-guide
"""
WDS

using HTTP
using JSON
using Printf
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

function getCubeMetadata(productIds...; debug_request=false, kwargs...)
    resp = wds_call("getCubeMetadata", [(; productId) for productId in productIds], "POST"; debug_request, kwargs...)
    debug_request && return resp
    return json_parse_body(resp)
end


end