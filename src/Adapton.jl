module Adapton

export Engine, Cell, Thunk, cell!, cellat, putcell!, readcell, project, peekcell, thunk!, force!,
       memo!, within, timed, counts, history, poke!

const Id = Tuple{String,String,Int}
const TOP = ("Here","Now",0)
struct Cell
    owner::Symbol
    name::String
end
struct Thunk
    owner::Symbol
    name::String
end

mutable struct Edge
    id::Int
    src::Id
    dst::Id
    kind::Symbol
    seen::Any
    projection::Any
    label::String
    start::Int
    stop::Int
    dirty::Bool
end
mutable struct Node
    id::Id
    key::Any
    space::String
    body::Any
    trace::Vector{Edge}
    result::Union{Nothing,Tuple{Int,Any}}
end
dirty(n) = any(e -> e.dirty, n.trace)

"""A synchronous graph. History capture is opt-in and retains all records."""
Base.@kwdef mutable struct Engine
    history::Bool = false
    counting::Bool = true
    owner::Symbol = gensym(:graph)
    nodes::Dict{String,Node} = Dict()
    readers::Dict{String,Vector{Edge}} = Dict()
    stack::Vector{Node} = Node[]
    clock::Int = 0
    serial::Int = 1000
    scope::String = ""
    totals::Vector{Int} = zeros(Int,10)
    pending::Union{Nothing,String} = nothing
    prior::Dict{String,Any} = Dict()
    captures::Vector{Any} = Any[]
    log::NamedTuple = (events=Any[], nodes=Any[], edges=Any[])
end
counts(g) = g.totals[1:6]
counts_v8(g) = copy(g.totals)
reset_stats!(g) = fill!(g.totals, 0)
history(g) = deepcopy(isempty(g.captures) ? g.log : merge(g.log,(checkpoints=g.captures,)))
export checkpoint!
function checkpoint!(g,root::Thunk)
    g.history || return nothing
    isempty(g.stack) && g.pending == name(g,root) || error("expected last outer force")
    g.pending = nothing
    previous, old = get(g.prior, root.name, (nothing, Dict()))
    current, rows = Dict{String,Any}(), Any[]
    for x in sort!(collect(keys(g.nodes)))
        n = g.nodes[x]
        cell = isnothing(n.body)
        ready = cell || !isnothing(n.result)
        v = cell ? n.key : ready ? n.result[2] : nothing
        current[x] = (n.id, ready, v)
        before, known, prior = get(old, x, (nothing,false,nothing))
        relation = !ready ? "unevaluated" : isnothing(before) ? "new" :
            !known ? "unknown" : same(prior,v) ? "same" : "changed"
        push!(rows, (; before, after=n.id, kind=cell ? "cell" : "result", relation))
    end
    eventCount = length(g.log.events)
    g.prior[root.name] = (eventCount, current)
    cp = (; eventCount, previousEventCount=previous, root=g.nodes[root.name].id, comparisons=rows)
    push!(g.captures, cp)
    deepcopy(cp)
end
qualify(g,x) = isempty(g.scope) ? x : string(g.scope,"(",x,")")
function within(f,g,x)
    old = g.scope
    g.scope = qualify(g,x)
    try
        f()
    finally
        g.scope = old
    end
end
function timed(f,g,span)
    before = counts(g)
    event(g,:timeBegin; span)
    try
        f()
    finally
        event(g,:timeEnd; span, counts=counts(g)-before)
    end
end

function event(g,kind; fields...)
    g.history && push!(g.log.events,(; metaTime=g.clock,type=string(kind),fields...))
end
function record(g,n::Node)
    g.history || return
    data = if isnothing(n.body)
        (type="nonThunk",value=repr(n.key))
    else
        result = isnothing(n.result) ? nothing : (n.result[1],repr(n.result[2]))
        (type="thunk",body=repr(n.key),trace=[e.id for e in n.trace],
         space=isempty(n.space) ? "Here" : n.space,result=result)
    end
    push!(g.log.nodes,(metaTime=g.clock,nodeId=n.id,node=data))
end
function record(g,e::Edge)
    g.history || return
    a = Dict("type"=>string(e.kind))
    e.kind in (:forceBegin,:force) && (a["thunk"]=repr(g.nodes[e.dst[1]].key))
    e.kind != :forceBegin && (a["value"]=repr(e.seen))
    isempty(e.label) || (a["projection"]=e.label)
    edge = (source=e.src,target=e.dst,action=a,metaTimes=(e.start,e.stop),
            status=e.dirty ? "signaled" : "aligned")
    push!(g.log.edges,(metaTime=g.clock,edgeId=e.id,edge=edge))
end
tracking(g) = g.history || !isempty(g.stack)
readers(g,x) = get!(Vector{Edge},g.readers,x)
function link(g,dst,kind,v,p=identity,label="")
    g.serial += 1
    src = isempty(g.stack) ? TOP : last(g.stack).id
    e = Edge(g.serial,src,dst,kind,v,p,label,g.clock,g.clock,false)
    isempty(g.stack) || push!(last(g.stack).trace,e)
    tracking(g) && push!(readers(g,dst[1]),e)
    record(g,e)
    e
end
function unlink!(g,n)
    for e in n.trace
        filter!(a -> a !== e, readers(g,e.dst[1]))
        event(g,:removeEdge;edgeId=e.id)
    end
    empty!(n.trace)
end
function mark!(g,e,flag)
    (g.history || g.counting) && e.src != TOP && (g.totals[flag ? 7 : 8] += 1)
    e.dirty = flag
    event(g,flag ? :edgeSignaled : :edgeAligned;edgeId=e.id)
    record(g,e)
end

# Numeric equality alone can conflate e.g. Int and Float64 across dispatch.
same(a,b) = typeof(a) === typeof(b) && isequal(a,b)
holds(e,n) = (e.kind == :put && same(e.seen,n.key)) ||
             (e.kind == :get && same(e.seen,e.projection(n.key)))

function signal!(g,n)
    pending = [(n.id[1],true)]
    started = false
    while !isempty(pending)
        x,direct = pop!(pending)
        for e in readers(g,x)
            e.kind == :put && e.src == TOP && continue
            started || event(g,:signalingBegin;nodeId=n.id)
            started = true
            e.dirty && continue
            (direct ? holds(e,n) : !(e.kind in (:force,:forceBegin))) && continue
            mark!(g,e,true)
            e.src == TOP || push!(pending,(e.src[1],false))
        end
    end
    started && event(g,:signalingEnd;nodeId=n.id)
end

function allocate!(g,x,key,body=nothing;poke=false)
    g.clock += 1
    old = get(g.nodes,x,nothing)
    if old !== nothing && isnothing(body) != isnothing(old.body)
        throw(ArgumentError("conflicting node kinds for $x"))
    end
    changed = old === nothing || !same(old.key,key)
    if changed
        if old !== nothing
            old in g.stack && error("cannot replace active thunk $x")
            for e in readers(g,x)
                if e.kind == :put && !same(e.seen,key) && any(f -> f.id == e.src,g.stack)
                    error("conflicting writes to $x")
                end
            end
            g.history || unlink!(g,old)
        end
        n = Node((x,"Now",g.clock),key,g.scope,body,Edge[],nothing)
        g.nodes[x] = n
        record(g,n)
        event(g,poke ? :pokeNode : :addNode;nodeId=n.id)
    end
    if !poke
        tracking(g) && event(g,:addEdge;edgeId=link(g,g.nodes[x].id,:put,key).id)
        (g.history || g.counting) && (g.totals[1] += 1)
    end
    old !== nothing && changed && signal!(g,g.nodes[x])
    nothing
end
function name(g,h)
    g.owner === h.owner || throw(ArgumentError("handle belongs to another graph"))
    h.name
end
cellat(g,x) = Cell(g.owner,x)
function cell!(g,x,v)
    c = cellat(g,qualify(g,x))
    putcell!(g,c,v)
    c
end
putcell!(g,c::Cell,v) = allocate!(g,name(g,c),v)
poke!(g,c::Cell,v) = allocate!(g,name(g,c),v;poke=true)
function peekcell(g,c::Cell)
    n = g.nodes[name(g,c)]
    isnothing(n.body) || throw(ArgumentError("expected cell at $(c.name)"))
    n.key
end
readcell(g,c::Cell) = project(identity,g,c,"")
function project(p,g,c::Cell,label)
    g.clock += 1
    v = p(peekcell(g,c))
    if tracking(g)
        e = link(g,(c.name,"Now",g.clock),:get,v,p,label)
        event(g,:addEdge;edgeId=e.id)
    end
    (g.history || g.counting) && (g.totals[2] += 1)
    v
end
function thunk!(f,g,x,key)
    handle = Thunk(g.owner,qualify(g,x))
    allocate!(g,handle.name,key,f)
    handle
end
memo!(f,g,x,key) = force!(g,thunk!(f,g,x,key))
function force!(g,t::Thunk)
    n = g.nodes[name(g,t)]
    isnothing(n.body) && throw(ArgumentError("expected thunk at $(t.name)"))
    v = demand!(g,n,nothing)
    (g.history || g.counting) && (g.totals[3] += 1)
    g.history && isempty(g.stack) && (g.pending = t.name)
    v
end

function repair!(g,n)
    while dirty(n)
        for e in n.trace
            e.dirty || continue
            (g.history || g.counting) && (g.totals[10] += 1)
            child = g.nodes[e.dst[1]]
            if e.kind == :force
                seen = e.seen
                same(demand!(g,child,e),seen) && !dirty(child) || return false
            elseif !holds(e,child)
                return false
            end
            mark!(g,e,false)
        end
    end
    true
end
function demand!(g,n,reuse)
    n in g.stack && error("cyclic demand")
    g.clock += 1
    x = n.id[1]
    cached = n.result
    e = reuse
    if isnothing(e)
        e = isnothing(cached) ? link(g,(x,"Now",g.clock),:forceBegin,nothing) :
            link(g,(x,"Now",g.clock),:force,cached[2])
    end
    if isnothing(cached)
        isnothing(reuse) && event(g,:addEdge;edgeId=e.id)
        event(g,:forceBegin;edgeId=e.id,cacheMiss=true)
        (g.history || g.counting) && (g.totals[4] += 1)
    else
        event(g,:forceBegin;edgeId=e.id,cacheHit=cached[1])
        stale = dirty(n)
        stale && event(g,:repairBegin;nodeId=n.id)
        if !stale || repair!(g,n)
            stale && (g.history || g.counting) && (g.totals[9] += 1)
            stale && event(g,:repairEnd;nodeId=n.id,outcome="aligned")
            event(g,:forceEnd;edgeId=e.id)
            (g.history || g.counting) && (g.totals[6] += 1)
            return cached[2]
        end
        unlink!(g,n)
        old = n.id
        g.clock += 1
        n.id = (x,"Now",g.clock)
        n.result = nothing
        record(g,n)
        event(g,:addNode;nodeId=n.id)
        event(g,:repairEnd;nodeId=old,outcome="reevaluated")
        (g.history || g.counting) && (g.totals[5] += 1)
    end
    start,outer = g.clock,g.scope
    g.scope = n.space
    push!(g.stack,n)
    v = try
        n.body()
    catch
        unlink!(g,n)
        rethrow()
    finally
        pop!(g.stack)
        g.scope = outer
    end
    g.clock += 1
    n.result = (g.clock,v)
    record(g,n)
    event(g,:forceEnd;edgeId=e.id)
    e.kind,e.seen,e.start,e.stop,e.dirty = :force,v,start,g.clock,false
    dirty(n) && mark!(g,e,true)
    event(g,:updateEdge;edgeId=e.id)
    record(g,e)
    v
end

export StandingGroup, observe!, stabilize!, release!, value!, counts_v8, reset_stats!

struct StandingGroup
    engine::Engine
    live::Vector{Pair{Symbol,Thunk}}
end
StandingGroup(g::Engine) = StandingGroup(g, Pair{Symbol,Thunk}[])
struct Observer
    group::StandingGroup
    id::Symbol
    root::Thunk
end
function observe!(group::StandingGroup, root::Thunk)
    force!(group.engine, root)
    id = gensym(:observer)
    push!(group.live, id => root)
    Observer(group, id, root)
end
function stabilize!(group::StandingGroup)
    for (_, root) in group.live
        force!(group.engine, root)
    end
    nothing
end
release!(h::Observer) = (filter!(p -> first(p) != h.id, h.group.live); nothing)
function value!(h::Observer)
    any(p -> first(p) == h.id, h.group.live) || error("released observer")
    force!(h.group.engine, h.root)
end
end
