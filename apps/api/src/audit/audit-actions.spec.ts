import fs from "node:fs";
import path from "node:path";

import { AUDIT_ACTIONS } from "./audit-actions";
import { AUDITED_MUTATION_ROUTES } from "./audit-route-catalog";

describe("audit action catalog", () => {
  it("contains unique stable action codes", () => {
    const actions = Object.values(AUDIT_ACTIONS);
    expect(new Set(actions).size).toBe(actions.length);
    expect(actions).toHaveLength(65);
  });

  it("requires a declared audit mapping for every HTTP mutation workflow", () => {
    const controllerRoot = path.resolve(__dirname, "..");
    const files = fs
      .readdirSync(controllerRoot, { recursive: true })
      .filter(
        (entry): entry is string =>
          typeof entry === "string" && entry.endsWith(".controller.ts"),
      );
    const mutationCount = files.reduce((count, file) => {
      const source = fs.readFileSync(path.join(controllerRoot, file), "utf8");
      return count + (source.match(/@(Post|Patch|Delete)\(/g)?.length ?? 0);
    }, 0);
    expect(AUDITED_MUTATION_ROUTES).toHaveLength(mutationCount);
    expect(
      AUDITED_MUTATION_ROUTES.every((route) =>
        Object.values(AUDIT_ACTIONS).includes(route.action),
      ),
    ).toBe(true);
  });
});
