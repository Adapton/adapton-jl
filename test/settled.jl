pushfirst!(LOAD_PATH, joinpath(@__DIR__, "json"))
using Adapton, JSON

function runplan(plan, output, mode)
    g = Engine(history=true)
    tasks = Dict{String,Thunk}()
    readsite(x) = readcell(g,cellat(g,x))
    function task(op,args)
        demand(i) = force!(g,tasks[args[i]])
        if op == "bad"
            first(readsite("guard")) == 0 && error("root-failure-" * args[1])
            return [1]
        end
        if op == "panel"
            demand(1)
            return readsite("published")
        elseif op == "checker"
            codes = Int[]
            for j in 0:parse(Int,args[1])-1
                stack = Tuple{Int,Int}[]
                for t in readsite("d$j")
                    if t > 0
                        push!(stack,(div(codes[t],100),0))
                    elseif t >= -2
                        push!(stack,(-t-1,0))
                    else
                        b,eb = pop!(stack)
                        a,ea = pop!(stack)
                        if t == -5
                            c,ec = pop!(stack)
                            push!(stack,(a,ea+eb+ec+(c!=2)+(a!=b)))
                        else
                            push!(stack,(t == -4 ? 2 : 0,ea+eb+(a!=0)+(b!=0)))
                        end
                    end
                end
                ty,errors = only(stack)
                push!(codes,100*ty+errors)
            end
            return codes
        end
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
    group = StandingGroup(g)
    handle = nothing
    for line in eachline(plan)
        a = String.(split(line))
        x = a[2]
        if a[1] == "cell"
            cell!(g,x,parse.(Int,a[3:end]))
        elseif a[1] == "task"
            tasks[x] = thunk!(() -> task(a[3],a[4:end]),g,x,a)
        elseif a[1] == "read"
            value!(handle)
        elseif a[1] == "sample"
            println("SAMPLE ",JSON.json(counts_v8(g)))
        elseif a[1] == "inspect"
            println("OUT ",JSON.json(readsite(x)))
        elseif a[1] == "observe"
            handle = observe!(group,tasks[x])
            checkpoint!(g,tasks[x])
        elseif a[1] == "batch"
            stabilize!(group)
            x == "paused" || checkpoint!(g,tasks[x])
        elseif a[1] == "release"
            release!(handle)
        elseif a[1] == "manual"
            force!(g,tasks[x])
            checkpoint!(g,tasks[x])
        elseif a[1] == "idle"
            continue
        else
            println("OUT ", JSON.json(force!(g,tasks[x])))
            mode == "on" && checkpoint!(g,tasks[x])
            println("COUNTS ", JSON.json(counts_v8(g)))
        end
    end
    open(io -> JSON.print(io,history(g)), output,"w")
end
runplan(ARGS...)
