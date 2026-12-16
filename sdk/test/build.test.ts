import { execFile } from "node:child_process";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { expect, test } from "vitest";

const SDK = fileURLToPath(new URL("../", import.meta.url));

// `npm run build` compiles src/ with tsconfig.build.json, which the typecheck script doesn't use:
// the package must still compile that way, or it can't be published.
test("src/ compiles with the npm package's tsconfig", async () => {
  const output = await promisify(execFile)("npx", ["tsc", "-p", "tsconfig.build.json", "--noEmit"], { cwd: SDK }).then(
    () => "",
    (error: unknown) => String((error as { stdout?: string }).stdout ?? error),
  );
  expect(output).toBe("");
}, 120_000);
