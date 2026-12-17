# Merge sorted, one-based integer vectors without mutating cached children.
function mergeprefix(a::Vector{Int}, b::Vector{Int}, cap::Int)
    cap >= 0 || throw(ArgumentError("negative prefix length"))
    n = length(a) + length(b)
    # Traverse both runs from the front at every demand, including All.
    forward_prefix(a, b, min(cap, n))
end

function forward_prefix(a::Vector{Int}, b::Vector{Int}, cap::Int)
    out = Vector{Int}(undef, cap)
    i = j = h = 1
    while h <= cap
        m = min(length(a) - i + 1, length(b) - j + 1, cap - h + 1)
        if m == 0
            i > length(a) && return copyto!(out, h, b, j, cap - h + 1)
            return copyto!(out, h, a, i, cap - h + 1)
        end
        @inbounds for t in h:h+m-1
            x, y = a[i], b[j]
            front_a = x <= y
            out[t] = ifelse(front_a, x, y)
            i += front_a
            j += !front_a
        end
        h += m
    end
    out
end
