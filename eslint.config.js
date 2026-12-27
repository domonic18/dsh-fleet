import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default tseslint.config(
  {
    ignores: ["node_modules/**", "coverage/**", "app/**", "docs/plan/**"],
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
);
