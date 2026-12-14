import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { expect, test } from 'vitest';

test('stylesheet color declarations use the shared tokens', () => {
  const stylesheet = readFileSync(resolve('src/styles.css'), 'utf8');
  const tokenStylesheet = readFileSync(resolve('src/style-tokens.css'), 'utf8');
  const root = /^:root\s*\{[^}]+\}/.exec(tokenStylesheet)?.[0];
  expect(root).toBeDefined();

  const tokens = [...(root ?? '').matchAll(/^\s*(--[\w-]+)\s*:/gm)].map((match) => match[1]);
  expect(new Set(tokens).size).toBe(tokens.length);
  const declarations = stylesheet.matchAll(/^\s*[\w-]+\s*:\s*([^;{}]+);/gm);
  const literalColors = [...declarations]
    .map((match) => match[1])
    .filter((value) => /#[\da-f]{3,8}\b|\b(?:rgb|rgba|hsl|hsla)\(/i.test(value));
  expect(literalColors).toEqual([]);
});
