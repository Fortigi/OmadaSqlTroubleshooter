# Contributing to OmadaSqlTroubleshooter

Thanks for helping improve the tool. This page covers the few things that are specific to this
repository: the one rule we ask every change to follow, where the tests live, and how a pull
request gets validated and merged.

## Every bug fix ships with its regression test

**A pull request that fixes a bug must also add the test that would have caught it.**

Not a test that exercises the area in general — the test that fails on the code as it was, and
passes on the code as it is. Write it first if you can; if you write it afterwards, revert your
fix once and watch the test go red, so you know it is actually testing the fix.

Why this rule and not a coverage target: the bugs this application has shipped were not in the
untested-on-paper corners, they were in seams that looked obvious — a date parsed with the current
culture, a config file that had gained a property, a cookie that was written under one name and
read under another. Each of those came back at least once. A regression test is the cheapest way
to make a fix permanent, and it is far cheaper to write while the failure is still reproducible in
front of you than six months later.

The same applies, in spirit, to a feature: land it with tests for the behaviour you are promising.

If a fix genuinely cannot be tested — it lives in code that only runs against a live tenant, or
only inside a rendered WebView2 control — say so in the pull request and explain why, rather than
leaving the reviewer to wonder. Often the answer is to extract the logic away from the UI first.
`Export-QueryResultFile` is the file-format dispatch lifted out of a `SaveFileDialog`, and
`Format-QueryResultSelection` with its `ConvertTo-SqlLiteral` / `ConvertTo-PowerShellLiteral`
helpers is the clipboard formatting lifted out of a `DataGrid` — both pulled into pure functions
precisely so they could be tested.

## Where the tests live

| Location | What it holds | When to add here |
|---|---|---|
| `tests/*.Tests.ps1` | Pester unit tests for a single function, dot-sourced straight from `src/`. | Anything that is pure logic. Most tests belong here. |
| `tests/e2e/` | The end-to-end suite: the real application, driven unattended against a fully mocked backend. | Behaviour that only appears once the real event handlers run. |
| `tests/mock/` | The mock Omada instance the E2E suite (and a manual `Launch-AppOnMock.ps1` session) runs against. | New backend responses the app needs to be driven through. |

Name a unit test file after the function it covers (`Get-UniqueQueryName.Tests.ps1`), so the build
can map a changed source file to the tests that cover it.

Two things worth knowing before you write one:

- **Do not reference `System.Windows.*` types.** CI runs the unit tests in a plain `pwsh` host
  where those assemblies do not resolve. Keep WPF on the other side of the seam.
- **Most functions start with a tracer preamble** that calls `ConvertTo-RedactedLogString`. Dot-source
  that function in your `BeforeAll` as well, or the function under test fails for an unrelated reason.

## Running the tests

```powershell
# Analyzer + unit tests + build. This is what CI runs on a pull request.
./build/build.ps1 -Task TestBuildOnly -BuildVersion '0.0.0'

# Just the unit tests
Invoke-Pester -Path ./tests -Output Detailed

# The end-to-end suite: real app, mocked backend, no tenant needed. Slow.
./build/build.ps1 -Task E2E
```

The E2E suite also runs nightly on `windows-latest` (`.github/workflows/e2e.yml`) and opens a
tracking issue if the scheduled run fails.

PSScriptAnalyzer gates the test run, so a style violation stops the build before a single test
executes. The repository's PowerShell conventions are Stroustrup braces, no aliases, full cmdlet
names in correct casing, spaces around operators, and aligned hashtable values.

The build modules - Pester, psake, PSDeploy, PSScriptAnalyzer, PSComplexity and PSMutant - are
pinned to exact versions in `build/BuildModules.psd1`; `build/InstallModules.ps1` installs and
`build/build.ps1` imports exactly those. Bump a version there, never by installing a newer module
locally.

## Quality gates: complexity and test strength

Passing tests prove the code ran, not that a test would notice it being wrong. Two more gates
answer that (issue #109), with their policy in `build/QualityGates.psd1`:

- **Complexity** ([PSComplexity](https://github.com/Fortigi/PSComplexity)): every function and
  event-handler script stays at or under **15 cyclomatic and 15 cognitive** complexity. Units that
  were already over when the gate was introduced are recorded in `complexity-baseline.json`; they
  may stay, but may not get worse.
- **Mutation testing** ([PSMutant](https://github.com/Fortigi/PSMutant)): small faults are injected
  into a copy of the source - `-eq` becomes `-ne`, `$true` becomes `$false`, `0` becomes `1` - and
  the file's own tests must fail. The share of faults they catch is the mutation score, and it must
  not drop below `Mutation.Thresholds.Break`. A file's tests are found by the naming convention
  above, so a correctly named test file is all it takes to be measured.

**On a pull request** only the changed `src/Lib` files are measured, and the result is posted as the
**Quality gates (changed code)** check. In practice:

- A new or touched function must be under the ceilings, unless it is already in the baseline.
- A touched file's tests must catch at least the threshold share of injected faults. Touching a
  weakly tested file therefore means strengthening its tests in the same pull request: the check
  lists every surviving mutant with its line and change, and each one is an assertion to add.
- Changed source with no test file of its own is listed as a warning.
- If you brought a baselined unit's score down, renamed it or removed its file, the check fails
  until the baseline follows: run `./build/build.ps1 -Task UpdateComplexityBaseline` and commit
  `complexity-baseline.json`. The task refuses to record a unit that got worse.

**Every week** `.github/workflows/quality-weekly.yml` measures the whole tree and keeps one bug per
gate up to date - complexity debt, a mutation score below the threshold, and build module pins with
a newer release - closing each bug once its gate passes again.

```powershell
# Reproduce the weekly run locally (writes buildoutput/quality/)
./build/build.ps1 -Task QualityFull
```

Some mutants cannot change behaviour at all; declare those under `Mutation.Equivalents` with the
reason, rather than writing a test that asserts nothing. PSMutant fails the run if a declaration is
ever killed or stops matching, so a declaration cannot quietly outlive the code it describes.

## Workflow changes: pin every action to a commit SHA

If your change touches a `.github/workflows/*.yml` file and adds or modifies a `uses:` line, pin it
to the full 40-character commit SHA of the release you mean, with the human-readable version as a
trailing comment:

```yaml
uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0
```

Not a tag, not a branch — a tag can be moved after the fact, and a moved tag on a workflow that
builds the module or publishes a release is a code-execution primitive against exactly that job.
Dependabot reads the trailing comment and keeps both the SHA and the comment current, so pinning
does not mean losing update notifications.

`tests/WorkflowActionPins.Tests.ps1` fails PR validation on any external `uses:` reference (one with
an `@ref`) that is not pinned this way, so an unpinned reference is caught before review rather than
relied on to be caught during it. A local composite action (`uses: ./some/path`, no `@ref` at all)
has nothing to pin - it is this repository's own code, checked out with the workflow - and is
correctly skipped.

Resolve a tag to its commit SHA with the GitHub API rather than trusting what a browser shows,
dereferencing an annotated tag if the response is one:

```bash
gh api repos/<owner>/<repo>/git/refs/tags/<tag> --jq '.object.sha,.object.type'
# if .object.type is "tag", the above is the tag object's own sha - dereference it:
gh api repos/<owner>/<repo>/git/tags/<sha> --jq '.object.sha'
```

## Branches

| Kind | Format |
|---|---|
| Feature | `feature/<description>` |
| Bug fix | `bugfix/<description>` |
| Hotfix | `hotfix/<description>` |
| Docs | `docs/<description>` |
| Release | `release/v<major>.<minor>.<patch>.<build>[-nightly]` |

`<description>` is lowercase, words separated by hyphens or underscores. Branch from `main`.

## Dependencies shared with OmadaWeb.PS and OmadaSql.PS

WebView2 is pinned here and in OmadaWeb.PS; ScriptDom is pinned here and in OmadaSql.PS. All three
modules can be loaded into one PowerShell session, and .NET holds one copy per assembly name there:
a module that asks for a newer version than the one already loaded silently gets the older one, and
for ScriptDom the assembly version does not even change between packages. Load order then decides
which bits each module runs on.

So a shared package moves in **every** repository that pins it, to the same version:

1. Bump the version in each repository's Dependabot manifest and refresh its lock
   (`./build/Update-DependencyLock.ps1 -Refresh` here).
2. Check the three working trees together:

   ```powershell
   ./build/Invoke-SharedDependencyAlignment.ps1 -OmadaWebPSRoot ../OmadaWeb.PS -OmadaSqlPSRoot ../OmadaSql.PS
   ```

   It fails on a version mismatch, and replays every load order of every shared assembly with each
   module's own loader to show which module would run on which file.

The same check runs daily against the `main` branch of all three repositories
(`.github/workflows/shared-dependency-alignment.yml`) and opens a tracking issue when they drift
apart. Which packages count as shared is derived from the three lock files; how each module loads
them is in `build/SharedDependencies.psd1`.

## UI changes

Colours, fonts and the shared styles live in `src/Lib/ui/Theme.xaml`, which is merged into every
window. Use its keys rather than literal colours, and start a new window from the template in
[docs/UI-THEME.md](docs/UI-THEME.md). A new keyboard shortcut goes in `Get-KeyboardShortcut`, which
the Help window lists and a test holds the menu bar to.

## Pull requests

1. Open the pull request against `main`. Describe what broke or was missing, what changed, and how
   you verified it — including the judgement calls a reviewer could reasonably have made
   differently.
2. **Validation does not start on its own.** Comment `/validate` on the pull request to run the
   analyzer, the unit tests and the build on `pwsh`. Post it as the most recent comment; a later
   comment cancels the run through the workflow's concurrency group. A Dependabot GitHub Actions
   update that passes the auto-merge policy is validated and merged without this; one that does not
   says why in a comment and is handled like any other pull request (see
   [Dependabot auto-merge](SECURITY.md#dependabot-auto-merge)).
3. Keep the branch up to date with `main` — validation refuses to run on a branch that is behind.
4. Resolve every review thread, automated ones included, before asking for a merge.

Please do not add AI-attribution trailers (`Co-Authored-By: Claude` and similar) to commits or
pull request descriptions.
