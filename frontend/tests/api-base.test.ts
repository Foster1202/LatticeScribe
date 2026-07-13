import assert from "node:assert/strict";
import test from "node:test";

import { resolveApiBaseUrl } from "../src/lib/apiBase.ts";

test("browser development keeps the localhost backend default", () => {
  assert.equal(resolveApiBaseUrl({}), "http://localhost:8000");
});

test("desktop production uses same-origin requests", () => {
  assert.equal(
    resolveApiBaseUrl({ VITE_LATTICESCRIBE_DESKTOP: "1" }),
    "",
  );
});

test("an intentionally empty explicit base remains empty", () => {
  assert.equal(resolveApiBaseUrl({ VITE_API_BASE_URL: "" }), "");
});

test("an explicit deployment URL overrides desktop mode", () => {
  assert.equal(
    resolveApiBaseUrl({
      VITE_LATTICESCRIBE_DESKTOP: "true",
      VITE_API_BASE_URL: "https://example.test/api/",
    }),
    "https://example.test/api",
  );
});
