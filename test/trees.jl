struct Work
    g::Engine
    k::Int
    sorting::Bool
    stop::Thunk
    counters::Dict{String,Int}
end
boundary(w,s) = level(s) >= 262144*w.k
leaf(s,xs) = (;s,xs)
fork(s,l,r) = (;s,l,r)
link(s,xs,next) = (;s,xs,next)
isleaf(a) = hasproperty(a,:xs)

function buildlist(g,n,seed)
    items = Tuple{String,Int}[]
    for i in 1:n
        seed = ((seed*48271) & 0xffffffff) % 0x7fffffff
        push!(items,(string(i),seed%(n*137)))
    end
    within(g,"inputList") do
        tail = nothing
        for item in reverse(items)
            s = first(item)
            tail = link(s,[item],cell!(g,s,tail))
        end
        cell!(g,"inputHead",tail)
    end
end
function chunk(w,x)
    xs,c = x.xs,x.next
    while true
        y = readcell(w.g,c)
        (isnothing(y) || boundary(w,y.s)) && break
        xs,c = vcat(xs,y.xs),y.next
    end
    cell!(w.g,x.s*"-leaf",leaf(x.s,xs)),c
end
function buildtree(w,c,l,parent,stop)
    x = readcell(w.g,c)
    isnothing(x) && return (l,stop)
    h = level(x.s)
    h>parent && return (l,c)
    a,rest = chunk(w,x)
    r,t = memo!(w.g,x.s*"-rec1",(rest,a,h,stop)) do
        buildtree(w,rest,a,h,stop)
    end
    f = cell!(w.g,x.s*"-binary",fork(x.s,l,r))
    memo!(w.g,x.s*"-rec2",(t,f,parent,stop)) do
        buildtree(w,t,f,parent,stop)
    end
end
function inputtree(w,head)
    within(w.g,"inputTree") do
        x = readcell(w.g,head)
        isnothing(x) && return nothing
        stop = cell!(w.g,"(nilList)",nothing)
        l,c = chunk(w,x)
        first(buildtree(w,c,l,typemax(Int),stop))
    end
end
function bump(w,name,n)
    w.counters[name] = get(w.counters,name,0)+n
    poke!(w.g,cellat(w.g,name),w.counters[name])
end
function advance(w,a,i)
    i < length(a.xs) ? (a,i+1) : (force!(w.g,a.next),1)
end
function mergestream(w,a,i,b,j)
    acc = Tuple{String,Int}[]
    while !isnothing(a) || !isnothing(b)
        left = isnothing(b) || (!isnothing(a) && a.xs[i][2] <= b.xs[j][2])
        item = left ? a.xs[i] : b.xs[j]
        if !isempty(acc) && boundary(w,item[1])
            bump(w,"chunkMerged",length(acc))
            key = (a,i,b,j)
            tail = thunk!(() -> mergestream(w,key...),w.g,item[1],key)
            return link(acc[1][1],acc,tail)
        end
        push!(acc,item)
        if left
            a,i = advance(w,a,i)
        else
            b,j = advance(w,b,j)
        end
    end
    isempty(acc) && return nothing
    bump(w,"chunkMerged",length(acc))
    link(acc[1][1],acc,w.stop)
end
function appendstream(w,a,b)
    isnothing(a) && return b
    tail = thunk!(w.g,a.s,(a,b)) do
        appendstream(w,force!(w.g,a.next),b)
    end
    link(a.s,a.xs,tail)
end
function reduceup(w,t)
    n = readcell(w.g,t)
    if isleaf(n)
        w.sorting || return link(n.s,n.xs,w.stop)
        return memo!(w.g,"chunkSort($(n.s))",n.xs) do
            bump(w,"chunkElements",length(n.xs))
            bump(w,"chunks",1)
            link(n.s,sort(n.xs,by=last),w.stop)
        end
    end
    memo!(w.g,n.s,n) do
        a,b = reduceup(w,n.l),reduceup(w,n.r)
        scope = w.sorting ? "cmerge" : "append"
        within(w.g,"$scope($(n.s))") do
            w.sorting ? mergestream(w,a,1,b,1) : appendstream(w,a,b)
        end
    end
end
outleaf(g,x) = cell!(g,x.s*"-oelement",leaf(x.s,x.xs))
function grow(g,x,l,parent)
    (isnothing(x) || level(x.s)>parent) && return (l,x)
    a,h = outleaf(g,x),level(x.s)
    r,rest = memo!(g,x.s*"-orec1",(x,a,h)) do
        grow(g,force!(g,x.next),a,h)
    end
    f = cell!(g,x.s*"-obinary",fork(x.s,l,r))
    memo!(() -> grow(g,rest,f,parent),g,x.s*"-orec2",(rest,f,parent))
end
function collectvalues(g,t)
    isnothing(t) && return Int[]
    n = peekcell(g,t)
    isleaf(n) ? last.(n.xs) : vcat(collectvalues(g,n.l),collectvalues(g,n.r))
end
function firstitems(g,t)
    n = readcell(g,t)
    isleaf(n) ? n.xs : firstitems(g,n.l)
end
function joinparts(g,l,r,tail)
    a,b = readcell(g,l),readcell(g,r)
    if isleaf(a) && isleaf(b)
        putcell!(g,l,leaf(a.s,vcat(a.xs,tail)))
        return l
    elseif !isleaf(a) && (isleaf(b) || level(a.s)>=level(b.s))
        putcell!(g,l,fork(a.s,a.l,joinparts(g,a.r,r,tail)))
        return l
    end
    putcell!(g,r,fork(b.s,joinparts(g,l,b.l,tail),b.r))
    r
end
function edittree(g,root,p,v)
    target = string(p+1)
    path = Tuple[]
    function replacechild(sub)
        isempty(path) && return putcell!(g,root,sub)
        parent,n,left = last(path)
        putcell!(g,parent,left ? fork(n.s,sub,n.r) : fork(n.s,n.l,sub))
    end
    t = readcell(g,root)
    while true
        a = readcell(g,t)
        if isleaf(a)
            if v != "remove"
                putcell!(g,t,leaf(a.s,[(s,s==target ? v : y) for (s,y) in a.xs]))
            elseif a.s != target
                putcell!(g,t,leaf(a.s,filter(e -> first(e)!=target,a.xs)))
            elseif length(a.xs)>1
                s = a.xs[2][1]
                sub = within(g,"inputTree") do
                    cell!(g,s*"-leaf",leaf(s,a.xs[2:end]))
                end
                replacechild(sub)
            else
                replacechild(isempty(path) ? nothing : pop!(path)[2].r)
            end
            return
        end
        if v=="remove" && a.s==target
            replacechild(joinparts(g,a.l,a.r,firstitems(g,a.r)[2:end]))
            return
        end
        left = p+1 < parse(Int,a.s)
        push!(path,(t,a,left))
        t = left ? a.l : a.r
    end
end
function trees(g,ex)
    n,mode = ex["n"],ex["mode"]
    head = buildlist(g,n,ex["seed"])
    stop = thunk!(() -> nothing,g,"(nilChunks)",())
    w = Work(g,ex["k"],startswith(mode,"sort-"),stop,Dict())
    tree = thunk!(() -> inputtree(w,head),g,"InTree",head)
    root = timed(g,"inputTree") do
        t = force!(g,tree)
        endswith(mode,"tree") ? cell!(g,"treeRoot",t) : nothing
    end
    out = thunk!(g,"OutTree",(tree,root)) do
        within(g,"outputTree") do
            t = isnothing(root) ? force!(g,tree) : readcell(g,root)
            isnothing(t) && return nothing
            x = reduceup(w,t)
            first(grow(g,force!(g,x.next),outleaf(g,x),typemax(Int)))
        end
    end
    observe(span) = emit(collectvalues(g,timed(() -> force!(g,out),g,span)))
    observe("outputTree")
    prev,nxt = collect(0:n-1),collect(2:n+1)
    cursor(i) = i==0 ? head : cellat(g,"inputList($i)")
    for (p,v) in ex["edits"]
        i = p+1
        timed(g,"edit") do
            if !isnothing(root)
                edittree(g,root,p,v)
            elseif v=="remove"
                putcell!(g,cursor(prev[i]),readcell(g,cursor(i)))
            else
                s = string(i)
                putcell!(g,cursor(prev[i]),link(s,[(s,v)],cursor(i)))
            end
        end
        observe("repair")
        if v=="remove"
            prev[i]>0 && (nxt[prev[i]]=nxt[i])
            nxt[i]<=n && (prev[nxt[i]]=prev[i])
        end
    end
end
