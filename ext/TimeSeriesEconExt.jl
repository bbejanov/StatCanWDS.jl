module TimeSeriesEconExt

using Dates
using StatCanWDS
using TimeSeriesEcon


function StatCanWDS.getseries(::Type{<:MVTSeries}, args...; kwargs...) 
    ws = StatCanWDS.getseries!(Workspace(), args...; kwargs...)
    return MVTSeries(;ws...)
end

StatCanWDS.getseries(::Type{<:AbstractWorkspace}, args...; kwargs...) = StatCanWDS.getseries!(Workspace(), args...; kwargs...)

function StatCanWDS._parse_series!(container::AbstractWorkspace, response_data)
    foreach(response_data) do res
        push!(container, Symbol(:V, res.vectorId) => to_TSeries(res))
    end
    return container
end

function to_TSeries(vec::NamedTuple)
    dp = vec.vectorDataPoint
    isempty(dp) && return zeros(0)
    fc = Val(dp[1].frequencyCode)
    fdd, ldd = extrema(x.refPer for x in dp)
    fd = date_stc2tse(fdd, fc)
    ld = date_stc2tse(ldd, fc)
    t = fill(NaN, fd:ld)
    for x in dp
        t[date_stc2tse(x.refPer, fc)] = StatCanWDS.float_value(x.value)
    end
    return t
end

# convert a Dates.Date + a frequency code from WDS to a TimeSeriesEcon MIT
date_stc2tse(d::Dates.Date, ::Val{N}) where {N} = error("Unknown WDS frequency code $N.")
date_stc2tse(d::Dates.Date, ::Val{1}) = TimeSeriesEcon.daily(d)
date_stc2tse(d::Dates.Date, ::Val{2}) = TimeSeriesEcon.weekly(d)
date_stc2tse(d::Dates.Date, ::Val{4}) = error("Biweekly frequency not supported by TimeSeriesEcon")
date_stc2tse(d::Dates.Date, ::Val{6}) = MIT{Monthly}(Dates.yearmonth(d)...)
date_stc2tse(d::Dates.Date, ::Val{7}) = error("Bimonthly frequency not supported by TimeSeriesEcon")
date_stc2tse(d::Dates.Date, ::Val{9}) = MIT{Quarterly{3}}(Dates.year(d), Dates.quarter(d))
date_stc2tse(d::Dates.Date, ::Val{11}) = MIT{HalfYearly{6}}(Dates.year(d), 1 + (Dates.quarter(d) < 3))
date_stc2tse(d::Dates.Date, ::Val{12}) = MIT{Yearly{12}}(Dates.year(d), 1)
date_stc2tse(d::Dates.Date, ::Val{13}) = error("Every 2 years frequency not supported by TimeSeriesEcon")
date_stc2tse(d::Dates.Date, ::Val{14}) = error("Every 3 years frequency not supported by TimeSeriesEcon")


end # module TimeSeriesEconExt