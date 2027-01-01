import js from "@eslint/js";
import tseslint from "typescript-eslint";

const parentBoundaries = ["../", "../../", "../../../"].flatMap((prefix) =>
  ["dsh-client", "engine"].flatMap((layer) => [`${prefix}${layer}`, `${prefix}${layer}/**`]),
);

export default tseslint.config(
  {
    ignores: ["node_modules/**", "coverage/**", "app/**", "docs/plan/**", "dist/**"],
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ["server/**/*.ts", "scripts/**/*.ts", "*.config.ts"],
    ignores: ["scripts/browser/**/*.ts"],
    languageOptions: {
      parserOptions: { project: "./tsconfig.json", tsconfigRootDir: import.meta.dirname },
    },
  },
  {
    files: ["scripts/browser/**/*.ts"],
    languageOptions: {
      parserOptions: { project: "./tsconfig.browser.json", tsconfigRootDir: import.meta.dirname },
    },
  },
  {
    files: ["server/**/*.ts", "scripts/**/*.ts"],
    rules: {
      "max-lines": ["error", { max: 350, skipBlankLines: false, skipComments: false }],
      "@typescript-eslint/no-misused-promises": "error",
      "@typescript-eslint/no-unnecessary-type-assertion": "error",
      "@typescript-eslint/no-floating-promises": "error",
      "@typescript-eslint/await-thenable": "error",
    },
  },
  {
    files: ["server/src/agents/**/*.ts", "server/src/im/**/*.ts"],
    rules: {
      "no-restricted-imports": ["error", { patterns: [{ group: parentBoundaries, message: "agents/im 不得越层依赖 dsh-client 或 engine" }] }],
    },
  },
  {
    files: ["server/src/**/*.ts"],
    rules: { "no-console": ["error", { allow: ["error"] }] },
  },
  {
    files: ["server/src/main.ts"],
    rules: { "no-console": "off" },
  },
);
