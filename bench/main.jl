using Adapton

function mergeprefix(a,b,k)
    out = Vector{Int}(undef,min(length(a)+length(b),k))
    i = j = 1
    for h in eachindex(out)
        if j>length(b) || (i<=length(a) && a[i]<=b[j])
            out[h] = a[i]
            i += 1
        else
            out[h] = b[j]
            j += 1
        end
    end
    out
end

function build(g,cells,i,l,r,k)
    if l+1 == r
        c = cells[l]
        return thunk!(() -> sort(readcell(g,c)),g,"t$i",c)
    end
    mid = (l+r)÷2
    a = build(g,cells,2i,l,mid,k)
    b = build(g,cells,2i+1,mid,r,k)
    thunk!(g,"t$i",(a,b,k)) do
        mergeprefix(force!(g,a),force!(g,b),k)
    end
end

function incremental(xs,edits,k)
    g = Engine()
    cells = [cell!(g,"x$i",x) for (i,x) in enumerate(xs)]
    root = build(g,cells,1,1,length(xs)+1,k)
    rows = [force!(g,root)]
    for (i,x) in edits
        putcell!(g,cells[i],x)
        push!(rows,force!(g,root))
    end
    rows
end

function plain(xs,edits)
    blocks = copy(xs)
    observe() = sort!(reduce(vcat,blocks))
    rows = [observe()]
    for (i,x) in edits
        blocks[i] = x
        push!(rows,observe())
    end
    rows
end

function trial(n,seed,m,rot)
    xs = [[(seed=seed*48271%2147483647) for _ in 1:256] for _ in 1:n÷256]
    edits = Tuple{Int,Vector{Int}}[]
    for i in 0:m-1
        p = 1+(11+37i)%length(xs)
        push!(edits,(p,[-i-1;xs[p][2:end]]))
    end
    caps = [0,256,n÷10,n]
    rows = Vector{Vector{Vector{Int}}}(undef,4)
    times = zeros(UInt64,4)
    for i in 0:3
        j = (i+rot)%4+1
        start = time_ns()
        rows[j] = j==1 ? plain(xs,edits) : incremental(xs,edits,caps[j])
        times[j] = time_ns()-start
    end
    for j in 2:4
        @assert rows[j] == [x[1:caps[j]] for x in rows[1]]
    end
    println(join(times," "))
end
for line in eachline()
    trial(parse.(Int,split(line))...)
end
