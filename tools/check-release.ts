#!/usr/bin/env bun
import { $ } from "bun";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { parseArgs } from "node:util";
import { benchmarkTable } from "./benchmark-table";

process.chdir(import.meta.dir + "/..");

const { values } = parseArgs({
  args: Bun.argv.slice(2),
  options: {
    "write-index": { type: "boolean" },
    target: { type: "string" },
    commits: { type: "string" },
  },
});

const version = readFileSync("VERSION", "utf8").trim();
const semver = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const files = readdirSync("changelog").filter((f) => f.endsWith(".md") && f !== "unreleased.md");

const versions = files
  .map((f) => f.slice(0, -3))
  .sort((a, b) => b.localeCompare(a, "en", { numeric: true }));

if (
  !semver.test(version) ||
  versions[0] !== version ||
  (values.target && values.target !== version)
)
  throw Error("VERSION, latest changelog and requested target must agree");

function sync(path: string, text: string) {
  if (values["write-index"]) writeFileSync(path, text);
  else if (readFileSync(path, "utf8") !== text)
    throw Error("Stale " + path + ". Run bun tools/check-release.ts --write-index");
}

const index = [
  "# beam-blood changelog",
  "",
  "Each release includes its compatibility results and 32 benchmark comparisons. See the [release guide](docs/releases.md) for the reproduction steps.",
  "",
  "[Work in progress](changelog/unreleased.md)",
  "",
  "| Version | Released | Notes |",
  "| --- | --- | --- |",
];

for (const v of versions) {
  if (!semver.test(v)) throw Error("Invalid version " + v);
  const path = "changelog/" + v + ".md";
  const entry = readFileSync(path, "utf8");
  const date = entry.match(/^- Released: (\d{4}-\d{2}-\d{2})$/m)?.[1];
  const summary = entry.match(/^## Notes\n\n- ([^|\n]+)$/m)?.[1];

  if (
    !entry.startsWith("# " + v + "\n") ||
    !date ||
    new Date(date).toISOString().slice(0, 10) !== date ||
    !summary
  )
    throw Error("Invalid release metadata in " + path);
  const data = readFileSync("changelog/benchmarks/" + v + ".txt", "utf8");
  const marker = /<!-- benchmarks:start -->[\s\S]*?<!-- benchmarks:end -->/g;

  if (entry.match(marker)?.length !== 1) throw Error("Need one benchmark section in " + path);
  sync(
    path,
    entry.replace(
      marker,
      () => "<!-- benchmarks:start -->\n" + benchmarkTable(data) + "\n<!-- benchmarks:end -->",
    ),
  );
  index.push("| [" + v + "](" + path + ") | " + date + " | " + summary + " |");
}

sync("CHANGELOG.md", index.join("\n") + "\n");

if (values.commits) {
  if (values.commits.startsWith("-") || !values.commits.includes(".."))
    throw Error("Expected BASE..HEAD");
  const subjects = (await $`git log --no-merges --format=%s ${values.commits} --`.text()).trimEnd();

  for (const subject of subjects.split("\n").filter(Boolean)) {
    if (
      !/^(feat|fix|perf|test|docs|build|ci|chore|refactor|style|revert)(\([\w.,/-]+\))?!?: \S/.test(
        subject,
      )
    )
      throw Error("Expected a Conventional Commit subject, got " + subject);
  }
}

console.log("Release checks passed for " + version);
