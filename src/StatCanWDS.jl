module StatCanWDS


using OrderedCollections
using Printf
using Dates

include("wds.jl")

"""
    global lang = "En" | "Fr"

Determines the language used by descriptions.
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

Base.show(io::IO, tbl::STC_Table) = (summary(io, tbl); print(io, tbl.productId, "(", "): ", tbl.meta[Symbol(:cubeTitle, lang)]))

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


end # module StatCanWDS
