# Session Start Protocol

Mandatory before any development work in this repo (human or agent).

## 1. Read, in this order
1. `memory/handover_session.md`: latest entry first. What changed, what is blocked, what is next.
2. `memory/todo.md`: the current milestone and open items.
3. `memory/project_context.md`: why this fork exists and what "done" means.
4. `memory/agent_profile.md` and `memory/philosophy.md`: how we work.
5. Task-specific: `architecture.md` / `mindmap.md` for structure, `instruction.md` for build and conventions, `test.md` before claiming done, `design.md` for any GUI change, `docs.md` before writing docs.

## 2. Reconcile memory with live state
Memory is point-in-time; the repo is truth.
```sh
git status && git log --oneline -10      # what actually landed
git diff --stat                           # uncommitted work in flight
ls output/                                # last packaged DMG
cat build/c4che/_cache.py | head -5       # is a configured build present?
```
If memory contradicts the repo, fix the memory file in the same session.

## 3. Orient with the knowledge graph
`graphify-out/` holds a graph of 2,575 source files (54k symbols). Use it before grepping blindly:
```sh
graphify query "how does the realtime process callback reach a Route?"
graphify path "AudioEngine" "DiskReader"
graphify explain "Session"
```
After structural changes: `graphify . --update` (see `.graphifyignore` for scope).

## 4. Understanding check (answer before coding)
- What does the code do now? (cite `file:line`)
- What should it do?
- Where does the difference live, and which other callers share that path?
- Does the change touch the realtime thread? (see architecture.md §Threads). If yes, no allocation, locks, or I/O there.

## 5. Operating rules
- **Zero hallucination:** every claim about code, APIs, flags, or versions is observed this session (file read, command output) or explicitly labelled *unverified*. Check `--help`, headers, `pkg-config --modversion` rather than recalling.
- **Token efficiency:** query the graph, read the slice you need (`sed -n a,bp`), batch independent tool calls, do not re-read files you just edited, do not paste large logs; grep them.
- **Finish what you start:** build, run, and test the affected flow before reporting. Log the session in `handover_session.md` before you stop.
