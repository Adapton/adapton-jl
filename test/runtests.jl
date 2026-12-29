using Adapton, Test

@testset "repair and graph isolation" begin
    for logging in (false,true)
        g = Engine(history=logging)
        x = cell!(g,"input",(2,0))
        parity = thunk!(g,"odd",x) do
            isodd(project(first,g,x,"first"))
        end
        view = thunk!(() -> force!(g,parity),g,"view",parity)
        @test !force!(g,view)
        for (v,want,n) in [((2,1),false,0),((4,1),false,1),((5,1),true,3)]
            putcell!(g,x,v)
            @test force!(g,view) == want
            @test counts(g)[5] == n
        end
        @test_throws ArgumentError readcell(Engine(),x)
        @test_throws ArgumentError cell!(g,"odd",2)
        num = cell!(g,"number",1)
        t = thunk!(() -> typeof(readcell(g,num)),g,"dispatch",num)
        @test force!(g,t) === Int
        putcell!(g,num,1.0)
        @test force!(g,t) === Float64
    end
end

@testset "changing dependencies" begin
    g = Engine()
    selector = cell!(g,"use_left",true)
    left,right = cell!(g,"left",10),cell!(g,"right",20)
    choice = thunk!(g,"choice",(selector,left,right)) do
        readcell(g,readcell(g,selector) ? left : right)
    end
    @test force!(g,choice) == 10
    putcell!(g,selector,false)
    @test force!(g,choice) == 20
    putcell!(g,left,100)
    @test force!(g,choice) == 20
    @test counts(g)[5] == 1
    putcell!(g,right,30)
    @test force!(g,choice) == 30
end

@testset "invalid writes" begin
    g = Engine()
    @test_throws ErrorException memo!(g,"bad",()) do
        cell!(g,"x",1)
        cell!(g,"x",2)
    end
end

@testset "handle kind is checked before reading" begin
    g = Engine()
    t = thunk!(() -> 99,g,"t",42)
    @test_throws ArgumentError readcell(g,cellat(g,"t"))
    @test force!(g,t) == 99
    c = cell!(g,"c",1)
    @test_throws ArgumentError force!(g,Thunk(c.owner,c.name))
end

include("../bench/merge.jl")

@testset "benchmark merges preserve cached inputs and prefix demand" begin
    runs = [Int[], [0], [1, 1], [-4, -1, 0, 0, 7], collect(-20:20),
            [typemin(Int), typemax(Int)]]
    for a in runs, b in runs
        left, right = copy(a), copy(b)
        expected = sort(vcat(a, b))
        for k in 0:length(expected)+1
            @test mergeprefix(a, b, k) == first(expected, k)
        end
        @test a == left && b == right
    end
    @test_throws ArgumentError mergeprefix([1], [2], -1)
end

@testset "a quiet sibling retains only its current reader" begin
    g = Engine()
    x, y = cell!(g,"x",0), cell!(g,"y",0)
    total = thunk!(() -> readcell(g,x) + readcell(g,y),g,"sum",(x,y))
    root = thunk!(() -> force!(g,total),g,"root",total)
    @test force!(g,root) == 0
    for i in 1:100
        putcell!(g,x,i%2)
        @test force!(g,root) == i%2
        @test sum(length,values(g.readers)) == 3
    end
    putcell!(g,y,7)
    @test force!(g,root) == 7
end
