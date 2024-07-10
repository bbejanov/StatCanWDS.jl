module StatCanWDS


using OrderedCollections
using Printf
using Dates


export STC_Cube, STC_Table
export STC_Coords, STC_Coords_Iter, STC_Coords_List, STC_Coords_Vec
export STC_Series
export gettable, getcube
export gettablecsv, getcubecsv
export print_dims, memberids
export getseries
export getseriesinfo
export coords2str

include("wds.jl")

"""
    global lang = "En"

Sets the default language used when printing descriptions. Must be one of `"En"`
or `"Fr"`.

Many functions in this package have a keyword parameter `lang=`, which can be
assigned at call time to explicitly specify the language. Use
`setglobal!(StatCanWDS, :lang, "Fr")` to modify the default.

"""
global lang = "En"


############################


const ProductIdType = Int

# For StatCan "Cube" and "Table" are the same thing - a collection of multidimensional data

"""
    struct STC_Table
        productId
        meta
    end
    const STC_Cube = STC_Table

A StatCan table (or cube) is uniquely identified by its Product ID.
"""
struct STC_Table
    productId::ProductIdType
    meta::NamedTuple
    function STC_Table(productId)
        val = WDS.getCubeMetadata(productId)
        obj = WDS.parse_object(val[1])
        return new(obj.productId, obj)
    end
end
const STC_Cube = STC_Table


function Base.show(io::IO, tbl::STC_Table)
    global lang
    summary(io, tbl)
    print(io, "(", tbl.productId, "): ", tbl.meta[Symbol(:cubeTitle, lang)])
end


"""
gettable(productId)
getcube(productId)


Download the meta data with the specified `productId`.
Cf. `getCubeMetadata` in the [WDS User Guide](https://www.statcan.gc.ca/en/developers/wds/user-guide)
"""
function gettable end
gettable(productId::AbstractString) = gettable(parse(Int, productId))
const _cachedtables = LittleDict(Int[], STC_Table[])
function gettable(productId::Integer)
    ret = get(_cachedtables, productId, nothing)
    if isnothing(ret)
        _cachedtables[productId] = ret = STC_Table(productId)
    end
    return ret
end
const getcube = gettable


############################

import .WDS.getallcubeslite
export gettablelite, getcubelite, getallcubeslite
gettablelite(productId::AbstractString) = gettablelite(parse(Int, productId))
gettablelite(productId::Integer) = getallcubeslite()[productId]
const getcubelite = gettablelite


############################


"""
    gettablecsv(productId)
    getcubecsv(productId)

Return the URL from which the full table csv file can be downloaded.    
Cf. `getFullTableDownloadCSV` in the [WDS User Guide](https://www.statcan.gc.ca/en/developers/wds/user-guide)

"""
function gettablecsv end
gettablecsv(productId; lang=lang) = WDS.getFullTableDownloadCSV(productId, lang)
gettablecsv(tbl::STC_Table; lang=lang) = WDS.getFullTableDownloadCSV(tbl.productId, lang)
const getcubecsv = gettablecsv


############################

"""
    findtable(pattern...; [lang=lang], [mustmatch=all], [verbose=true])

Search the titles of all tables published by StatCan for the given `pattern` and
return a `Vector{Int}` containing the matching product ids. 

Multiple patterns can be given as positional arguments or in a `Vector`. Each
pattern can be a string, character, or a regular expression (the `needle` of
`occursin`).

If multiple patterns are supplied, then `mustmatch` can be set to `all` or
`any`.
"""
function findtable end
const findcube = findtable
export findtable, findcube
findtable(pattern::Union{AbstractString,AbstractChar,AbstractPattern}...; kwargs...) = findtable([pattern...]; kwargs...)
function findtable(patterns::Vector;
    lang::AbstractString=lang, mustmatch::Function=all, verbose::Bool=true)
    allcubes = getallcubeslite()
    search_field_name = Symbol("cubeTitle" * lang)
    found_ids = Int[]
    for cube in values(allcubes)
        search_field = cube[search_field_name]
        if mustmatch(pat -> occursin(pat, search_field), patterns)
            push!(found_ids, cube.productId)
            verbose && println(cube.productId, ": \"", search_field, "\"")
        end
    end
    return found_ids
end


############################


"""
    print_dims([io::IO,] cube::STC_Table; [members=], [lang=])

Print all valid dimensions in the given table. Optionally, if `members=true`,
also print all members in each dimension.
"""
function print_dims end
print_dims(cube::STC_Cube; members=false, lang=lang) = print_dims(Base.stdout, cube; members, lang)
function print_dims(io::IO, cube::STC_Cube; members=false, lang=lang)
    for (id, dim) in cube.meta.dimension
        name = dim[Symbol(:dimensionName, lang)]
        @printf io "% 4d: \"%s\"\n" id name
        members || continue
        for (id, mem) in dim.member
            name = mem[Symbol(:memberName, lang)]
            @printf io "   % 4d: \"%s\"\n" id name
        end
    end
end


############################

export findmember
findmember(cube::Integer, args...; kwargs...) = findmember(getcube(cube), args...; kwargs...)
findmember(cube::STC_Table, dimPos::Integer, args...; kwargs...) = findmember(cube.meta.dimension[dimPos].member, args...; kwargs...)
findmember(members::LittleDict{Int, <:NamedTuple}, args...; kwargs...) = findmember(members.vals, args...; kwargs...)
findmember(members::Vector{<:NamedTuple}, pattern::Union{AbstractString,AbstractChar,AbstractPattern}...; kwargs...) = findmember(members, [pattern...]; kwargs...)
function findmember(members::Vector{<:NamedTuple}, patterns::Vector;
    lang::AbstractString=lang, mustmatch::Function=all, verbose::Bool=true)
    search_field_name = Symbol("memberName" * lang)
    found_ids = Int[]
    for member in members
        search_field = member[search_field_name]
        if mustmatch(pat -> occursin(pat, search_field), patterns)
            push!(found_ids, member.memberId)
            verbose && println(member.memberId, ": \"", search_field, "\"")
        end
    end
    return found_ids
end


############################


import .WDS.getcodeset
export getcodeset


############################


"""
    memberids(cube, dimPosId)

Lookup and return a list of all valid member ids for the given dimension of the
given cube/table.

Corner cases: 1) if cube is `nothing`, return an empty list, i.e. `Int[]`; 2) if
`dimPosId` is not a valid dimension id for the given cube, return an empty list.

"""
function memberids end
memberids(::Nothing, dimPosId) = Int[]
_memberids(dim::NamedTuple) = collect(keys(dim.member))
function memberids(cube::STC_Table, dimPosId::Integer)
    dims = cube.meta.dimension
    haskey(dims, dimPosId) || return Int[]
    return _memberids(dims[dimPosId])
end


############################


"""
    struct STC_Coords
        productId
        coords
    end

Instances of `STC_Coords` refer to a specific time series by product Id and a
list of coordinates. 
"""
struct STC_Coords{N}
    productId::ProductIdType
    coords::NTuple{N,Int}
end

function STC_Coords(productId::Int, coords::AbstractString)
    STC_Coords(productId, tuple(filter(!iszero, map(x -> parse(Int, x), split(coords, '.')))...))
end

function checkmember(dimId, dim, c)
    if !haskey(dim.member, c)
        throw(ArgumentError("Invalid coordinate in dimension $(dimId) - memberId=$(c) does not exist."))
    end
end

function checkcoords(cube, coords)
    dims = cube.meta.dimension
    if length(coords) != length(dims)
        throw(ArgumentError("Cube has $(length(dims)) dimensions; $(length(coords)) coordinates given."))
    end
    for (c, (dimId, dim)) in zip(coords, dims)
        checkmember(dimId, dim, c)
    end
end

Base.@propagate_inbounds STC_Coords(cube::STC_Cube, coords::Vararg{Int,N}) where {N} = STC_Coords(cube, coords)
Base.@propagate_inbounds STC_Coords(cube::STC_Cube, coords::NTuple{N,Int}) where {N} = begin
    @boundscheck checkcoords(cube, coords)
    STC_Coords{N}(cube.productId, coords)
end

function coords2str(c::STC_Coords{N}, ::Val{true}=Val(true)) where {N}
    join(Iterators.flatten((c.coords, Iterators.repeated(0, 10 - N))), '.')
end

function coords2str(c::STC_Coords{N}, ::Val{false}) where {N}
    join(c.coords, '.')
end

abstract type STC_Coords_Iter{N} end

Base.convert(::Type{T}, x::Tuple) where {T<:STC_Coords_Iter} = T(x...)

struct STC_Coords_Vec{N} <: STC_Coords_Iter{N}
    productId::ProductIdType
    coords::Vector{NTuple{N,Int}}
end


Base.length(cl::STC_Coords_Vec) = length(cl.coords)
function _yield_coords_vec(x::STC_Coords_Vec{N}, iter) where {N}
    isnothing(iter) && return iter
    return STC_Coords{N}(x.productId, iter[1]), iter[2]
end
Base.iterate(x::STC_Coords_Vec) = _yield_coords_vec(x, iterate(x.coords))
Base.iterate(x::STC_Coords_Vec, state) = _yield_coords_vec(x, iterate(x.coords, state))

"""
    struct STC_Coords_List
        productId
        coords
    end

Instances of `STC_Coords_List` specify a collection of time series from the same
table. When creating an instance, the caller must specify a selection of memberIds for each dimension. 
The selections may be specified as follows:
 * `0` means select all member Ids in this dimension
 * a number means select this exact member Id
 * a `Vector` or `Tulpe` of numbers means select the listed member Ids.

Instances of `STC_Coords_List` can be iterated, yielding a sequence of [`STC_Coords`](@ref).

To see the meanings of dimensions and members use [`print_dims`](@ref)

```julia
julia> tbl = getcube(36100580);

julia> cl = STC_Coords_List(tbl, 1, 2, 0, [1,4,7,11]);
STC_Coords_List{4}(36100580, [[1], [2], [1, 2], [1, 4, 7, 11]])

julia> map(StatCanWDS.coords2str, cl)
8-element Vector{String}:
 "1.2.1.1.0.0.0.0.0.0"
 "1.2.2.1.0.0.0.0.0.0"
 "1.2.1.4.0.0.0.0.0.0"
 "1.2.2.4.0.0.0.0.0.0"
 "1.2.1.7.0.0.0.0.0.0"
 "1.2.2.7.0.0.0.0.0.0"
 "1.2.1.11.0.0.0.0.0.0"
 "1.2.2.11.0.0.0.0.0.0"

```

"""
struct STC_Coords_List{N} <: STC_Coords_Iter{N}
    productId::ProductIdType
    coords::NTuple{N,Vector{Int}}
end

# Base.convert(::Type{STC_Coords_List}, x::Tuple) = STC_Coords_List(x...)

const CoordSelection = Union{Integer,AbstractVector{<:Integer},NTuple{N,Integer} where N}
const CoordsList = Union{AbstractVector{<:CoordSelection},NTuple{N,CoordSelection} where N}

@inline STC_Coords_List(productId::AbstractString, args...) = STC_Coords_List(parse(Int, productId), args...)
STC_Coords_List(productId::ProductIdType, args::CoordSelection...) = STC_Coords_List(productId, args)
function STC_Coords_List(productId::ProductIdType, args::CoordsList)
    N = length(args)
    coords = Vector{Vector{Int}}(undef, N)
    for (i, c) in enumerate(args)
        if c == 0
            cube = getcube(productId)
            coords[i] = _memberids(cube.meta.dimension[i])
        elseif c isa Integer
            coords[i] = Int64[c]
        else
            coords[i] = Int64[c...]
        end
    end
    return STC_Coords_List{N}(productId, tuple(coords...))
end



# @inline STC_Coords_List(productId::ProductIdType, args...) = STC_Coords_List(gettable(productId), args...)
# @inline STC_Coords_List(cube::STC_Cube, clists::Union{Int,Vector{Int},NTuple{N,Int} where N}...) = STC_Coords_List(cube, clists)
# function STC_Coords_List(cube::STC_Cube, clists::NTuple{N, Union{Int,Vector{Int},NTuple{N1,Int} where N1}}) where N
#     dims = cube.meta.dimension
#     # N = length(dims)
#     if length(dims) != N
#         throw(ArgumentError("Cube has $N dimensions; $(length(clists)) coordinates given."))
#     end
#     coords = Vector{Vector{Int}}(undef, N)
#     for (i, (dimId, dim), c) in zip(1:N, dims, clists)
#         if c == 0
#             # 0 means that all members of this dimension are to be downloaded
#             coords[i] = _memberids(dim)
#         elseif c isa Int
#             # an integer means that this specific member is to be downloaded
#             checkmember(dimId, dim, c)
#             coords[i] = Int[c]
#         else
#             # a Vector or a Tuple means that the listed members are to be downloaded
#             for cc in c
#                 checkmember(dimId, dim, cc)
#             end
#             coords[i] = Int[c...]
#         end
#     end
#     return STC_Coords_List{N}(cube.productId, coords)
# end

Base.length(cl::STC_Coords_List) = prod(length, cl.coords)

function _yield_coords(cl::STC_Coords_List{N}, ci, iter) where {N}
    isnothing(iter) && return iter
    inds, state = iter
    return STC_Coords{N}(cl.productId, tuple(@inbounds(cl.coords[i][inds[i]] for i = 1:N)...)), (ci, state)
end
function Base.iterate(cl::STC_Coords_List)
    ci = CartesianIndices(tuple((eachindex(c) for c in cl.coords)...))
    return _yield_coords(cl, ci, iterate(ci))
end
function Base.iterate(cl::STC_Coords_List, (ci, state))
    return _yield_coords(cl, ci, iterate(ci, state))
end


############################


struct STC_Series
    stc_coords::Union{Nothing,STC_Coords}
    vectorId::Union{Nothing,Int}
    frequencyCode::Union{Nothing,Int}
    data::LittleDict{Dates.Date,Float64}
    function STC_Series(data; stc_coords=nothing, vectorId=nothing, frequencyCode=nothing)
        new(stc_coords, vectorId, frequencyCode, data)
    end
end

function Base.:(==)(a::STC_Series, b::STC_Series)
    !isnothing(a.stc_coords) && !isnothing(b.stc_coords) && a.stc_coords != b.stc_coords && return false
    !isnothing(a.vectorId) && !isnothing(b.vectorId) && a.vectorId != b.vectorId && return false
    !isnothing(a.frequencyCode) && !isnothing(b.frequencyCode) && a.frequencyCode != b.frequencyCode && return false
    return a.data.keys == b.data.keys && a.data.vals == b.data.vals
end

float_value(::Nothing) = NaN
float_value(::Missing) = NaN
float_value(x::Number) = Float64(x)
float_value(x::AbstractString) = (isempty(x) || error("Non-numeric value $x"); NaN)

function STC_Series(val::NamedTuple)
    vectorId = val.vectorId
    stc_coords = STC_Coords(val.productId, val.coordinate)
    dp = val.vectorDataPoint
    frequencyCode = isempty(dp) ? nothing : dp[1].frequencyCode
    data = LittleDict(
        [x.refPer for x in dp], [float_value(x.value) for x in dp]
    )
    return STC_Series(data; stc_coords, vectorId, frequencyCode)
end


_fetch_parse_series!(result, request_data) = _parse_series!(result, _fetch_series(request_data))
_fetch_series(request_data::AbstractVector{<:NamedTuple{(:productId, :coordinate, :latestN)}}) = WDS.getDataFromCubePidCoordAndLatestNPeriods(request_data)
_fetch_series(request_data::AbstractVector{<:NamedTuple{(:vectorId, :latestN)}}) = WDS.getDataFromVectorsAndLatestNPeriods(request_data)
function _parse_series!(result, response_data)
    foreach(response_data) do res
        push!(result, Symbol(:V, res.vectorId) => STC_Series(res))
    end
    return result
end


function _getseries_in_batches!(result, iter, batch_size)
    peel = Iterators.peel(iter)
    isnothing(peel) && return result
    first, rest = peel
    request_data = typeof(first)[first]
    for next in rest
        push!(request_data, next)
        if length(request_data) == batch_size
            _fetch_parse_series!(result, request_data)
            empty!(request_data)
        end
    end
    if !isempty(request_data)
        _fetch_parse_series!(result, request_data)
    end
    return result
end


"""
    getseries(<vector ids>; <parameters>)
    getseries(<coordinates>; <parameters>)

Download data for the given coordinates or vector ids. Return a dictionary in
which the keys are vector numbers and the values are instances of
[`STC_Series`](@ref)

In the first form the vector ids must be integer numbers (no leading "V") and
can be given as multiple positional arguments or as a single collection (tuple
of vector).

In the second form the coordinates must be specified as one or multiple
instances of [`STC_Coords_List`](@ref) or [`STC_Coords_Vec`](@ref).

Possible keyword parameters include `batch_size` and `latestN`. The default
`batch_size` is 300, which is the maximum allowed by WDS. The default `latestN`
is set to a large number (`10_000`), with the intention to download all
available data.
"""
function getseries end
getseries(args...; kwargs...) = getseries!(LittleDict(Symbol[], STC_Series[]), args...; kwargs...)


# method for downloading from cube and coordinates
getseries!(container, cls::STC_Coords_Iter...; batch_size=300, latestN=10_000) = getseries!(container, cls; batch_size, latestN)
function getseries!(container, cls::Union{AbstractVector{STC_Coords_Iter},Tuple{Vararg{STC_Coords_Iter}}}; batch_size=300, latestN=10_000)
    return _getseries_in_batches!(container,
        Iterators.map(Iterators.flatten(cls)) do stc_coords
            (; stc_coords.productId, coordinate=coords2str(stc_coords), latestN)
        end,
        batch_size)
end

# method for downloading from 
getseries!(container, vectorIds::Int...; batch_size=300, latestN=10_000) = getseries!(container, vectorIds; batch_size, latestN)
function getseries!(container, vectorIds::Union{AbstractVector{Int},Tuple{Vararg{Int}}}; batch_size=300, latestN=10_000)
    return _getseries_in_batches!(container,
        Iterators.map(vectorIds) do vectorId
            (; vectorId, latestN)
        end,
        batch_size)
end


############################


function getseriesinfo(vectorId::Int)
    WDS.getSeriesInfoFromVector(vectorId)[1]
end

function getseriesinfo(coords::STC_Coords)
    WDS.getSeriesInfoFromCubePidCoord((; coords.productId, coordinate=coords2str(coords)))[1]
end


end # module StatCanWDS
