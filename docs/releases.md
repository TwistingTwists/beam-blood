# Releasing beam-blood

The runtime version lives in `VERSION`. The Blood compiler pin lives in `workspace.blood`. They advance independently. Publish each tested release from main, keeping optimization experiments on their own branches. The first three planned minor versions are 0.1.0, 0.2.0 and 0.3.0. Use patch versions for compatible fixes. Never move an existing tag.

## While developing

Use Conventional Commits, for example `perf(vm): skip uniform mailbox prefixes`, `fix(vm): invalidate a receive index on urgent delivery` or `docs(release): record timing results`. Use a scope when it adds context. Explain any breaking change in the body. Merge commits are exempt from the subject check. Keep the existing checks in scripts/check-commits.py.

Record user-visible changes, limitations and candidate timings in [unreleased notes](../changelog/unreleased.md). Give both sides of a performance comparison the same workload, compiler, flags, host and scheduler settings. Record the baseline commit and any regressions. A faster isolated operation does not imply an application speedup.

## Collect the release benchmarks

Use a clean checkout on an idle Linux host with Bun, GNU timeout, OTP 29 JIT and the pinned Blood compiler. Follow [the release checks](../TESTING.md) and document missing coverage. Record the host, revision, executable checksum and build flags. Run from the repository root.

```sh
version=0.4.0
scripts/install-blood.sh
scripts/blood check
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
sha256sum vm-cli
VM="$PWD/vm-cli" bun tools/bench-release 6 > "changelog/benchmarks/$version.txt"
```

The runner compiles each Erlang module once. It alternates OTP and Blood, requires matching answers and records timings in microseconds. Workloads time themselves after warmup. Each release uses 13 sequential workloads, four further cases from the AOT experiments at bca02ae and 15 concurrent workloads. The extra Erlang fixtures are in bench/vm/release. They run on both JITs. No AOT compiler is needed.

## Prepare the release

Copy the structure of the previous version to `changelog/<version>.md`. Set the heading, release date, revision and toolchain. Use a short first bullet under Notes for the index. Record verification and exclusions, replace old timing commentary and retain the benchmark markers. Move only changes included in this version out of the unreleased file. The checker regenerates tables from raw observations and rejects incomplete rounds, missing workloads and inconsistent answers.

```sh
echo "$version" > VERSION
bun tools/check-release.ts --write-index --target "$version"
bun test tools/release.test.ts
bun tools/check-release.ts --target "$version"
git diff --check
git add VERSION CHANGELOG.md changelog README.md
git commit -m "chore(release): prepare $version"
bun tools/check-release.ts --commits v0.3.0..HEAD
```

Use the previous release tag for the commit range. Review the diff and push main. From a clean checkout at that exact commit, authenticate gh for TwistingTwists and run the dry run first. The publish command creates the GitHub release and tag together. It does not push commits or send notifications to other services.

```sh
bun tools/release --target "$version"
bun tools/release --target "$version" --publish
gh release view "v$version" -R TwistingTwists/beam-blood
```
