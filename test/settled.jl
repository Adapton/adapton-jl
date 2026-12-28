pushfirst!(LOAD_PATH, joinpath(@__DIR__, "json"))
using Adapton, JSON

function runplan(plan, output, mode)
    g = Engine(history=true)
    tasks = Dict{String,Thunk}()
    readsite(x) = readcell(g,cellat(g,x))
    function task(op,args)
        demand(i) = force!(g,tasks[args[i]])
        op == "leaf" && return readsite(args[1])
        op == "end" && return [parse(Int,args[1])]
        op == "first" && return [first(readsite("published"))]
        op == "wrap" && return demand(1)
        if op == "publish"
            xs = demand(1)
            cell!(g,"published",xs)
            return xs
        elseif op == "observe"
            xs = demand(1)
            demand(2)
            return xs
        elseif op == "range"
            return filter(x -> parse(Int,args[2]) <= x < parse(Int,args[3]), demand(1))
        elseif op == "gate"
            return first(readsite("present")) == 1 ? vcat(demand(2),demand(3)) : [parse(Int,args[1])]
        end
        op == "join" && return vcat(demand(1),demand(2))
        op == "merge" && return sort(vcat(demand(1),demand(2)))
        error(op)
    end
    for line in eachline(plan)
        a = String.(split(line))
        x = a[2]
        if a[1] == "cell"
            cell!(g,x,parse.(Int,a[3:end]))
        elseif a[1] == "task"
            tasks[x] = thunk!(() -> task(a[3],a[4:end]),g,x,a)
        else
            println("OUT ", JSON.json(force!(g,tasks[x])))
            mode == "on" && checkpoint!(g,tasks[x])
            println("COUNTS ", JSON.json(counts_v8(g)))
        end
    end
    open(io -> JSON.print(io,history(g)), output,"w")
end
runplan(ARGS...)
