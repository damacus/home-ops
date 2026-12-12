import { execFileSync } from "node:child_process";
import { closeSync, mkdtempSync, openSync, readFileSync, realpathSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

// The CLI can exit before a large write to a pipe has drained.
export function readCatalogueOutput(command, args, timeout) {
  const directory = mkdtempSync(join(tmpdir(), "grounded-docs-catalogue-"));
  try {
    const path = join(directory, "catalogue.json");
    const stdout = openSync(path, "w", 0o600);
    try {
      execFileSync(command, args, { stdio: ["ignore", stdout, "inherit"], timeout });
    } finally {
      closeSync(stdout);
    }
    return readFileSync(path, "utf8");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

/** Sync only reviewed sources, through the worker; never open its SQLite file. */
export function syncCatalog(sources, run) {
  const libraries = JSON.parse(run(["list", "--output", "json"]));
  if (!Array.isArray(libraries)) throw new Error("Invalid library catalogue response");
  for (const source of sources) {
    const library = libraries.find((item) => item.name === source.library);
    const existing = library?.versions.find((item) => item.version === source.version);
    if (existing) {
      if (existing.sourceUrl !== source.url) {
        throw new Error(`${source.library}: source URL differs; review before replacing data`);
      }
      if (["running", "queued", "updating"].includes(existing.status)) {
        throw new Error(`${source.library}: indexing already active; retry after it completes`);
      }
      if (existing.status === "failed") {
        throw new Error(`${source.library}: failed crawl; repair stored options using the README before retrying`);
      }
      run(["refresh", source.library, "--version", source.version]);
    } else {
      run([
        "scrape", source.library, source.url, "--version", source.version,
        "--max-pages", String(source.maxPages), "--max-depth", String(source.maxDepth),
        "--max-concurrency", "2", "--scope", source.scope ?? "subpages", "--ignore-errors=false",
        ...(source.excludePatterns ?? []).flatMap((pattern) => ["--exclude-pattern", pattern]),
        ...(source.scrapeMode ? ["--scrape-mode", source.scrapeMode] : []),
      ]);
    }
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  try {
    const sources = JSON.parse(readFileSync(new URL("sources.json", import.meta.url), "utf8"));
    const server = process.env.GROUNDED_DOCS_SERVER_URL;
    if (!server) throw new Error("GROUNDED_DOCS_SERVER_URL is required");
    syncCatalog(sources, (args) => {
      console.error(`Grounded Docs: ${args[0]} ${args[1] ?? ""}`);
      const cliArgs = [
        "/app/dist/index.js", ...args, "--server-url", server,
        "--config", "/etc/grounded-docs/config.yaml",
      ];
      const timeout = 3_600_000;
      if (args[0] === "list") return readCatalogueOutput(process.execPath, cliArgs, timeout);
      return execFileSync(process.execPath, cliArgs, { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], timeout });
    });
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
