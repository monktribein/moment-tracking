import eslint from '@eslint/js';
import prettier from 'eslint-config-prettier';
import tseslint from 'typescript-eslint';

// Paths are relative to the repo root: npm run lint runs ESLint from there (cd ..), so the pharma API
// module in ../pharma/api is linted with the same rules as backend/src.
export default tseslint.config(
  { ignores: ['**/node_modules/**', 'backend/dist/**', 'backend/coverage/**', 'backend/src/database/**/*.generated.ts', 'pharma/api/test/**'] },
  eslint.configs.recommended,
  ...tseslint.configs.recommended,
  prettier,
  {
    files: ['backend/src/**/*.ts', 'pharma/api/**/*.ts'],
    languageOptions: {
      parserOptions: { projectService: true, tsconfigRootDir: import.meta.dirname },
      globals: { Buffer: 'readonly', process: 'readonly', fetch: 'readonly', URL: 'readonly', console: 'readonly', setTimeout: 'readonly' },
    },
    rules: {
      '@typescript-eslint/no-explicit-any': 'off',
      '@typescript-eslint/no-unsafe-function-type': 'off',
      '@typescript-eslint/no-unused-vars': ['error', { argsIgnorePattern: '^_' }],
      '@typescript-eslint/consistent-type-imports': 'error',
    },
  },
  {
    files: ['backend/src/**/*.spec.ts', 'pharma/api/**/*.spec.ts'],
    languageOptions: { globals: { describe: 'readonly', it: 'readonly', expect: 'readonly', jest: 'readonly' } },
  },
);
