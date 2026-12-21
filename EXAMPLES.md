# Follow a type error through three edits

Run this small example from the repository root. It uses the same checker as the standard’s `typecheck` experiment with the first three edits. Eight pairs give sixteen definitions. Each `b` uses its corresponding `a` and the preceding `b`, starting with zero.

```sh
julia --project=test/json -e 'using Pkg; Pkg.instantiate()'
julia --project test/driver.jl '{"name":"typecheck","kind":"typecheck","shape":"small","n":8,"k":0,"edits":[[0,"same"],[0,"new"],[0,"orig"]]}' history.json
```

Read the first two entries of each answer. The checker encodes each definition as `100 × type code + error count`. Int has code 0 and Float has code 1.

| Demand | Definition of `a0` | `a0`, `b0` | What changed |
|---|---|---|---|
| Initial | `0` | `0, 0` | Both are integers. |
| Same type | `0 + 1000` | `0, 0` | The expression changed, but its type stayed Int. |
| New type | `1.5` | `100, 1` | Integer addition flags the Float operand. Its result is still Int. |
| Restore | `0` | `0, 0` | The error disappears. |

The driver writes the graph history to `history.json`.

## Read the implementation

Look at `lookup` inside `typecheck`. It projects one side of each branch, then projects one spelling from the final bucket.

- [Type checker and hash trie](test/driver.jl)
- [Driver](test/check.py)
- [List trees and merge sort](test/trees.jl)
- [Chunking and trie grid](test/portable.jl)
- [Agreement runner](test/check.py)

The [shared manifest](https://github.com/Adapton/adapton-consensus/blob/6100b0d81a0299af1ea570226327404397ffd49e/experiments.json) also covers two rename workloads and scope changes. The [trie grid](https://github.com/Adapton/adapton-consensus/blob/6100b0d81a0299af1ea570226327404397ffd49e/standard/general-chunking.md) varies the chunk boundaries and the branching layout. [Watch type checking after an edit](https://adapton.github.io/adapton-reports/026/#movie).
