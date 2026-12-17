pushfirst!(LOAD_PATH, joinpath(@__DIR__, "json"))
using Adapton, JSON

function trial(dir)
    g = Engine(history=true)
    bodies = Dict{String,Vector{String}}()
    chunks = Dict{String,Thunk}()
    function execute(id)
        words = bodies[id]
        i = 2
        word() = words[(i += 1) - 1]
        regs = Any[]
        reg() = regs[parse(Int,word()) + 1]
        while i <= length(words)
            op = word()
            v = if op == "N"
                parse(Int,word())
            elseif op == "P"
                (reg(),reg())
            elseif op == "F"
                reg()[1]
            elseif op == "S"
                reg()[2]
            elseif op == "A"
                reg() + reg()
            elseif op == "C"
                a,b,x,y = reg(),reg(),reg(),reg()
                a == b ? x : y
            elseif op == "W"
                cell!(g,word(),reg())
            elseif op == "R"
                cellat(g,word())
            elseif op == "G"
                readcell(g,reg())
            elseif op == "Q"
                force!(g,chunks[word()])
            elseif op == "M"
                let name=word(), key=word()
                    memo!(() -> execute(key),g,name,key)
                end
            else
                error("Unknown operation: ",op)
            end
            push!(regs,v)
        end
        regs[parse(Int,words[1])+1]
    end
    open(joinpath(dir,"julia.out"),"w") do out
        for line in eachline(joinpath(dir,"program"))
            parts = String.(split(line))
            tag = parts[1]
            if tag == "B"
                bodies[parts[2]] = parts[3:end]
            elseif tag == "I"
                execute(parts[2])
            elseif tag == "T"
                let name=parts[2], key=parts[3]
                    chunks[name] = thunk!(() -> execute(key),g,name,key)
                end
            elseif tag == "D"
                row = Int[]
                for id in parts[2:end]
                    xs = execute(id)
                    while xs != 0
                        push!(row,xs[1])
                        xs = xs[2]
                    end
                end
                println(out,"OUT ",JSON.json(row))
            else
                error("Unknown command: ",tag)
            end
        end
    end
    open(io -> JSON.print(io,g.log),joinpath(dir,"julia.json"),"w")
end
foreach(trial, ARGS)
