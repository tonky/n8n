#!/usr/bin/env node
// Guard for `_target_scope`'s cross-package `*.{test,spec,stories}.*` ignore rule:
// fails if any file under packages/A imports a `*.{test,spec,stories}.*` file from packages/B.
import { readdirSync, readFileSync, existsSync } from 'node:fs';
import { dirname, join, relative, resolve, sep } from 'node:path';

const ROOT = resolve(process.argv[2] ?? process.cwd());
const PKGS_DIR = join(ROOT, 'packages');
const SKIP_DIRS = new Set(['node_modules', 'dist', '.turbo', 'coverage', '.git']);
const CODE_RE = /\.(?:[cm]?[jt]sx?|vue)$/;
const IMPORT_RE =
	/(?:from\s+|import\s*\(\s*|require\s*\(\s*)['"]([^'"]+\.(?:test|spec|stories)(?:\.[cm]?[jt]sx?)?)['"]/g;

const pkgRoots = [];
const codeFiles = [];

function walk(dir) {
	for (const entry of readdirSync(dir, { withFileTypes: true })) {
		if (SKIP_DIRS.has(entry.name)) continue;
		const full = join(dir, entry.name);
		if (entry.isDirectory()) {
			if (existsSync(join(full, 'package.json'))) pkgRoots.push(full);
			walk(full);
		} else if (entry.isFile() && CODE_RE.test(entry.name)) {
			codeFiles.push(full);
		}
	}
}

walk(PKGS_DIR);
pkgRoots.sort((a, b) => b.length - a.length);

function ownerOf(absPath) {
	return pkgRoots.find((r) => absPath === r || absPath.startsWith(r + sep)) ?? null;
}

const violations = [];
for (const file of codeFiles) {
	const owner = ownerOf(file);
	if (!owner) continue;
	const text = readFileSync(file, 'utf8');
	let m;
	IMPORT_RE.lastIndex = 0;
	while ((m = IMPORT_RE.exec(text)) !== null) {
		const spec = m[1];
		let isCrossPkg = false;
		if (spec.startsWith('.')) {
			const targetOwner = ownerOf(resolve(dirname(file), spec));
			isCrossPkg = targetOwner !== null && targetOwner !== owner;
		} else if (spec.startsWith('@/') || spec.startsWith('~/') || spec.startsWith('#/')) {
			// Package-local Vite/TS path alias (e.g. `@/app/stores/...` inside editor-ui).
			isCrossPkg = false;
		} else {
			isCrossPkg = true;
		}
		if (isCrossPkg) {
			const line = text.slice(0, m.index).split('\n').length;
			violations.push(`${relative(ROOT, file)}:${line} -> ${spec}`);
		}
	}
}

if (violations.length > 0) {
	console.error(
		`Cross-package test/spec/stories import(s) found (violates _target_scope ignore contract):\n` +
			violations.map((v) => `  - ${v}`).join('\n'),
	);
	process.exit(1);
}

console.log(
	`check-cross-pkg-test-imports: 0 violations across ${codeFiles.length} files (${pkgRoots.length} packages).`,
);
