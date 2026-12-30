#!/usr/bin/env bun
// Publish only a reviewed, pushed main revision. Dry run by default.
import { $ } from "bun";
import { parseArgs } from "node:util";

process.chdir(import.meta.dir + "/..");

const repo = "TwistingTwists/beam-blood";

const { values } = parseArgs({
  args: Bun.argv.slice(2),
  options: {
    target: { type: "string" },
    publish: { type: "boolean" },
  },
});

const version = values.target;

if (!version) throw Error("Pass --target X.Y.Z");

await $`bun tools/check-release.ts --target ${version}`;

const tag = "v" + version;
const head = (await $`git rev-parse HEAD`.text()).trim();
const main = (await $`gh api repos/${repo}/commits/main --jq .sha`.text()).trim();

if (main !== head) throw Error("Push the intended release commit to main first");

if ((await $`git status --porcelain`.text()).trim()) throw Error("Use a clean release worktree");

if ((await $`git tag --list ${tag}`.text()).trim()) throw Error("Tag already exists locally");

const tags = await $`gh api --paginate repos/${repo}/tags --jq '.[].name'`.text();

const releases =
  await $`gh release list -R ${repo} --limit 1000 --json tagName --jq '.[].tagName'`.text();

const stable = (tags + "\n" + releases)
  .split("\n")
  .filter((v) => /^v\d+\.\d+\.\d+$/.test(v))
  .sort((a, b) => b.localeCompare(a, "en", { numeric: true }));

for (const existing of stable) {
  if (existing.localeCompare(tag, "en", { numeric: true }) >= 0)
    throw Error("Version must be newer than " + existing);
}

// The first release introduces this policy after the imported history.
const base = stable[0] ?? "a0a9e0c9e12ed265cc808afcfc353025e9491634";

await $`git merge-base --is-ancestor ${base} HEAD`;

await $`bun tools/check-release.ts --commits ${base + "..HEAD"}`;

const notes = "changelog/" + version + ".md";

console.log(tag, head, notes);

if (values.publish) {
  await $`gh release create ${tag} -R ${repo} --target ${head} --title ${"beam-blood " + version} --notes-file ${notes} --latest`;
} else console.log("Dry run. Add --publish to publish this release.");
