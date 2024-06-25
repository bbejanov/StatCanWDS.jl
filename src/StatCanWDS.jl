module StatCanWDS


using OrderedCollections
using Printf
using Dates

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
export STC_Cube, STC_Table

function Base.show(io::IO, tbl::STC_Table)
    global lang
    summary(io, tbl)
    print(io, tbl.productId, "(", "): ", tbl.meta[Symbol(:cubeTitle, lang)])
end

"""
    gettable(productId)
    getcube(productId)


Download the meta data with the specified `productId`.
"""
gettable(productId) = STC_Table(productId)
const getcube = gettable
export gettable, getcube


############################


"""
    print_dims([io::IO,] cube::STC_Table; [members=], [lang=])

Print all valid dimensions in the given table. Optionally, if `members=true`,
also print all members in each dimension.
"""
function print_dims end
export print_dims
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


const global _codesets = LittleDict{Symbol,LittleDict}()
# export getcodeset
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
        merge!(_codesets, WDS.getCodeSets())
    end
    return get(_codesets, Symbol(which), nothing)
end


############################


"""
    memberids(cube, dimPosId)

Lookup and return a list of all valid member ids for the given dimension of the
given cube/table.

Corner cases: 1) if cube is `nothing`, return an empty list, i.e. `Int[]`; 2) if
`dimPosId` is not a valid dimension id for the given cube, return an empty list.

"""
function memberids end
export memberids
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
export STC_Coords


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

to_string(c::STC_Coords{N}) where {N} = join(Iterators.flatten((c.coords, Iterators.repeated(0, 10 - N))), '.')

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

julia> map(StatCanWDS.to_string, cl)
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
struct STC_Coords_List{N}
    productId::ProductIdType
    coords::Vector{Vector{Int}}
end
export STC_Coords_List

function STC_Coords_List(cube::STC_Cube, clists::Union{Int,Vector{Int},NTuple{N,Int} where N}...)
    dims = cube.meta.dimension
    N = length(dims)
    if length(clists) != N
        throw(ArgumentError("Cube has $N dimensions; $(length(clists)) coordinates given."))
    end
    coords = Vector{Vector{Int}}(undef, N)
    for (i, (dimId, dim), c) in zip(1:N, dims, clists)
        if c == 0
            # 0 means that all members of this dimension are to be downloaded
            coords[i] = _memberids(dim)
        elseif c isa Int
            # an integer means that this specific member is to be downloaded
            checkmember(dimId, dim, c)
            coords[i] = Int[c]
        else
            # a Vector or a Tuple means that the listed members are to be downloaded
            for cc in c
                checkmember(dimId, dim, cc)
            end
            coords[i] = Int[c...]
        end
    end
    return STC_Coords_List{N}(cube.productId, coords)
end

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




end # module StatCanWDS
