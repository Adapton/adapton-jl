pushfirst!(LOAD_PATH, joinpath(@__DIR__, "json"))
using Adapton, JSON

# SipHash-1-3, fixed zero key, with independent level lanes.
function hashname(s)
    a,b,c,d = 0x736f6d6570736575,0x646f72616e646f6d,0x6c7967656e657261,0x7465646279746573
    function mix()
        a += b
        b = bitrotate(b,13) ⊻ a
        a = bitrotate(a,32)
        c += d
        d = bitrotate(d,16) ⊻ c
        a += d
        d = bitrotate(d,21) ⊻ a
        c += b
        b = bitrotate(b,17) ⊻ c
        c = bitrotate(c,32)
    end
    bytes = collect(codeunits(s))
    append!(bytes,zeros(UInt8,7-length(bytes)%8))
    push!(bytes,ncodeunits(s)%UInt8)
    for block in reinterpret(UInt64,bytes)
        m = ltoh(block)
        d ⊻= m
        mix()
        a ⊻= m
    end
    c ⊻= UInt64(255)
    for _ in 1:3
        mix()
    end
    a ⊻ b ⊻ c ⊻ d
end
function level(s)
    h = hashname(s)
    sum(trailing_zeros((h >> (16*i))%UInt16) << (6*i) for i in 0:3)
end
emit(xs) = println("OUT ", JSON.json(xs))

function typecheck(g,ex)
    @assert ex["shape"] == "small"
    n,k = ex["n"],ex["k"]
    depth = ndigits(n-1,base=2,pad=0)
    function emptyctx(path)
        v = if length(path)>depth
            Dict{String,Int}()
        else
            r = emptyctx(path*"1")
            (emptyctx(path*"0"),r)
        end
        cell!(g,"ctx($path)",v)
    end
    function insert(c,x,ty,path="/")
        node = readcell(g,c)
        next = if node isa Dict
            merge(node,Dict(x=>ty))
        elseif isodd(hashname(x) >> (length(path)-1))
            (node[1],insert(node[2],x,ty,path*"1"))
        else
            (insert(node[1],x,ty,path*"0"),node[2])
        end
        cell!(g,"ctx-$x($path)",next)
    end
    function lookup(c,x)
        for i in 0:depth-1
            right = isodd(hashname(x)>>i)
            c = project(right ? last : first,g,c,right ? "right" : "left")
        end
        project(m -> get(m,x,3),g,c,"key "*x)
    end
    dest(x) = cellat(g,"defs(def-$x-value)")
    errors(x) = cellat(g,"errors($x)")
    init = cell!(g,"defs(init)",emptyctx("/"))
    steps = Tuple[]
    for i in 0:n-1
        a,b = "a$i","b$(i-1)"
        push!(steps,(a,i,i==0 ? init : dest(b)),("b$i",(a,i==0 ? 0 : b),dest(a)))
    end
    symbol(i) = "def-"*steps[i][1]
    starts = [i for i in eachindex(steps) if i==1 || level(symbol(i)) >= k*262144]
    ranges = [a:b-1 for (a,b) in zip(starts,[starts[2:end]; length(steps)+1])]
    function make(range)
        s = symbol(first(range))
        chunk = steps[range]
        t = thunk!(g,"defs($s-step)",chunk) do
            for (x,e,before) in chunk
                prev = readcell(g,before)
                ty,errs = memo!(g,"check-"*x,(prev,e)) do
                    if e isa Tuple
                        (0,count(y -> y isa String && lookup(prev,y) != 0,e))
                    else
                        (Int(e isa AbstractFloat),0)
                    end
                end
                putcell!(g,errors(x),errs)
                putcell!(g,dest(x),insert(prev,x,ty))
            end
        end
        s,t
    end
    function tree(items)
        isempty(items) && return nothing
        i = argmax(map(item -> level(item[1]),items))
        s,t = items[i]
        l,r = tree(items[1:i-1]),tree(items[i+1:end])
        thunk!(g,"defs($s-node)",(l,t,r)) do
            isnothing(l) || force!(g,l)
            force!(g,t)
            isnothing(r) || force!(g,r)
            nothing
        end
    end
    root = tree(map(make,ranges))
    final = dest(steps[end][1])
    function observe()
        force!(g,root)
        readcell(g,final)
        ctx = readcell(g,final)
        emit([100*lookup(ctx,x)+readcell(g,errors(x)) for (x,_,_) in steps])
    end
    observe()
    for (i,op) in ex["edits"]
        idx = 2i+1
        x,_,before = steps[idx]
        e = op=="same" ? (i,1000) : op=="new" ? 1.5 : i
        steps[idx] = (x,e,before)
        make(only(filter(r -> idx in r,ranges)))
        observe()
    end
end

include("trees.jl")
ex = JSON.parse(ARGS[1])
g = Engine(history=true)
ex["kind"]=="typecheck" ? typecheck(g,ex) : trees(g,ex)
open(io -> JSON.print(io,g.log), ARGS[2],"w")
