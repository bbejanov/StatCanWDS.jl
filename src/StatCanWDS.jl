module StatCanWDS



include("wds.jl")


# For StatCan "Cube" and "Table" are the same thing - a collection of multidimensional data
struct Table
    productId::Int
    meta::NamedTuple
    function Table(productId)
        list = WDS.getCubeMetadata(productId)
        val = list[1]
        if val["status"] != "SUCCESS"
            error(JSON.json(val))
        end
        meta = val["object"]
        return new(meta["productId"], (; (Symbol(k) => v for (k, v) in meta)...))
    end
end
const Cube = Table

export gettable, getcube
gettable(productId) = Table(productId)
const getcube = gettable



end # module StatCanWDS
