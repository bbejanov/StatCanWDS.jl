module StatCanWDS


using OrderedCollections
using Printf
using Dates

include("wds.jl")

"""
    global lang = "En" | "Fr"

Determines the language of descriptions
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
        val = WDS.getCubeMetadata(productId)[1]
        meta = val["object"]
        val["status"] == "SUCCESS" || error(meta)
        return new(parse(Int, meta["productId"]), _dict_to_namedtuple(meta))
    end
end
const STC_Cube = STC_Table
export STC_Cube, STC_Table

Base.show(io::IO, tbl::STC_Table) = (summary(io, tbl); @printf(io, "(%d): %s ", tbl.productId, tbl.meta[Symbol(:cubeTitle, lang)]))

_dict_to_namedtuple(_init::Function, d::AbstractDict) = (; (Symbol(k) => _init(Val(Symbol(k)), v) for (k, v) in d)...)
_dict_to_namedtuple(::Function, d) = d
_dict_to_namedtuple(d) = _dict_to_namedtuple(_init_field, d)

_init_field(::Val, v) = v
_init_field(::Val, v::AbstractDict) = _dict_to_namedtuple(v)  
_init_field(::Val, v::AbstractArray) = map(_dict_to_namedtuple, v)
const stc_date_fmt = Dates.DateFormat("yyyy-mm-dd")
const stc_datetime_fmt = Dates.DateFormat("yyyy-mm-ddTHH:MM:SS")
_init_field(::Val{:releaseTime}, v) = Dates.DateTime(v, stc_datetime_fmt)
_init_field(::Val{:cubeStartDate}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:cubeEndDate}, v) = Dates.Date(v, stc_date_fmt)
_init_field(::Val{:archiveStatusCode}, v) = parse(Int, v)
_init_field(::Val{:productId}, v) = parse(Int, v)
_init_field(::Val{:dimension}, dims::AbstractArray) = (
    keys = [dim["dimensionPositionId"] for dim in dims];
    vals = [_dict_to_namedtuple(dim) for dim in dims];
    LittleDict(keys, vals)
)
_init_field(::Val{:member}, members::AbstractArray) = (
    keys = [member["memberId"] for member in members];
    vals = [_dict_to_namedtuple(member) for member in members];
    LittleDict(keys, vals)
)

export gettable, getcube
gettable(productId) = STC_Table(productId)
const getcube = gettable

############################

export print_dims
function print_dims(cube::STC_Cube; members=false, lang=lang)
    for (id, dim) in cube.meta.dimension
        name = dim[Symbol(:dimensionName, lang)]
        @printf "% 4d: \"%s\"\n" id name
        members || continue
        for (id, mem) in dim.member
            name = mem[Symbol(:memberName, lang)]
            @printf "   % 4d: \"%s\"\n" id name
        end
    end
end

############################




end # module StatCanWDS
