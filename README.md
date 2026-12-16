# adapton-jl
Demand-driven incremental computation in Julia.

```julia
using Adapton
g = Engine()
x = cell!(g, "input", (2, "a"))
odd = thunk!(g, "odd", x) do
    isodd(project(first, g, x, "first"))
end
@assert !force!(g, odd)
putcell!(g, x, (2, "b"))  # projection unchanged
@assert !force!(g, odd)
putcell!(g, x, (3, "b"))
@assert force!(g, odd)
```

Use one graph per synchronous computation. Names resolve in the current
scope. A thunk key must identify its code and all changing captures.
Handles belong to one graph. Use readcell for tracked reads and peekcell
only for observations outside a thunk. Values must behave as immutable
snapshots. In particular, replace arrays instead of mutating them in place.
The engine checks type and isequal. Composite values need equality that
preserves the distinctions your computations observe.

Engine(history=true) retains the full history. counts returns puts, gets,
forces, cache misses, re-evaluations and reuses, in that order. Discard the
graph after an evaluation error. The engine is synchronous and has no
external dependencies.

## Consensus v4

With Julia 1.10, Python 3 and a sibling checkout of
[adapton-consensus](https://github.com/Adapton/adapton-consensus) at tag v4,
run these commands from this directory. Only the test driver needs JSON.jl.

```sh
julia --project -e 'using Pkg; Pkg.test()'
julia --project=test/json -e 'using Pkg; Pkg.instantiate()'
python3 test/check.py ../consensus
```

The native Julia driver runs the small type checker and the list and tree
edits with and without sorting. Python invokes the upstream comparison on
the resulting outputs and JSON histories. Adapted from
[adapton-py](https://github.com/Adapton/adapton-py) under Apache-2.0.
