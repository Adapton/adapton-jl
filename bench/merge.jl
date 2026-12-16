# Merge sorted, one-based integer vectors without mutating cached children.
function mergeprefix(a::Vector{Int}, b::Vector{Int}, cap::Int)
    cap >= 0 || throw(ArgumentError("negative prefix length"))
    n = length(a) + length(b)
    cap < n && return forward_prefix(a, b, cap)
    out = Vector{Int}(undef, n)
    i = j = h = 1
    u, v = length(a), length(b)
    # Each iteration can consume two entries from either run. Halving the
    # shorter remaining length keeps the front and back reads disjoint.
    while h <= n ÷ 2
        m = min(u - i + 1, v - j + 1) ÷ 2
        m == 0 && break
        @inbounds for t in h:h+m-1
            x, y = a[i], b[j]
            p, q = a[u], b[v]
            # Equal keys come from a at the front and b at the back.
            front_a = x <= y
            back_a = p > q
            out[t] = ifelse(front_a, x, y)
            out[n+1-t] = ifelse(back_a, p, q)
            i += front_a
            j += !front_a
            u -= back_a
            v -= !back_a
        end
        h += m
    end
    # Finish the middle, including odd lengths and exhausted runs.
    for t in h:n+1-h
        if j > v || (i <= u && a[i] <= b[j])
            out[t] = a[i]
            i += 1
        else
            out[t] = b[j]
            j += 1
        end
    end
    out
end

# A truncated demand needs only the front. Neither run can be exhausted
# before the last iteration of a group of m outputs.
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
