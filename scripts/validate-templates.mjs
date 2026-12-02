#!/usr/bin/env node
/**
 * Validates DevHub Backstage Scaffolder templates (`v1beta3`), parameter
 * guardrails across both frontend AJV (`@rjsf/validator-ajv8`) and backend
 * (`jsonschema`), and full skeleton dry-rendering via Backstage's template handler.
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(SCRIPT_DIR, '..');
const BACKSTAGE_DIR = path.join(REPO_ROOT, 'backstage');
const require = createRequire(path.join(BACKSTAGE_DIR, 'package.json'));

const yaml = require('yaml');
const { Validator: JsonSchemaValidator } = require('jsonschema');
const { customizeValidator } = require('@rjsf/validator-ajv8');
const { templateEntityV1beta3Validator } = require('@backstage/plugin-scaffolder-common');
const { createTemplateRenderer } = require('nunjitsu');
const { createTemplateActionHandler } = require(
  path.join(
    BACKSTAGE_DIR,
    'node_modules/@backstage/plugin-scaffolder-backend/dist/scaffolder/actions/builtin/fetch/templateActionHandler.cjs.js',
  ),
);

const RESERVED_NAMES = [
  'default',
  'kube-system',
  'kube-public',
  'kube-node-lease',
  'argocd',
  'monitoring',
  'civicpulse',
  'devhub',
  'traefik',
  'postgres',
];

const TEMPLATE_SPECS = [
  {
    name: 'nodejs-express-microservice',
    configTarget: '../../../templates/nodejs-template/template.yaml',
    relPath: 'templates/nodejs-template/template.yaml',
    language: 'nodejs',
    sampleValidName: 'orders-api',
    sampleAltName: 'billing-worker',
    expectedFiles: [
      '.dockerignore',
      '.github/workflows/ci.yaml',
      '.gitignore',
      'Dockerfile',
      'README.md',
      'catalog-info.yaml',
      'kubernetes/deployment.yaml',
      'kubernetes/service.yaml',
      'package.json',
      'src/server.js',
      'tests/server.test.js',
    ],
  },
  {
    name: 'python-fastapi-microservice',
    configTarget: '../../../templates/python-template/template.yaml',
    relPath: 'templates/python-template/template.yaml',
    language: 'python',
    sampleValidName: 'catalog-worker',
    sampleAltName: 'audit-sync',
    expectedFiles: [
      '.dockerignore',
      '.github/workflows/ci.yaml',
      '.gitignore',
      'Dockerfile',
      'README.md',
      'catalog-info.yaml',
      'kubernetes/deployment.yaml',
      'kubernetes/service.yaml',
      'pytest.ini',
      'requirements-dev.txt',
      'requirements.txt',
      'src/__init__.py',
      'src/main.py',
      'tests/__init__.py',
      'tests/test_main.py',
    ],
  },
];

function resolvePythonBin() {
  for (const bin of ['python3', 'python']) {
    try {
      execFileSync(bin, ['--version'], { stdio: 'pipe' });
      return bin;
    } catch {
      // Try next binary name
    }
  }
  throw new Error('Neither python3 nor python is available on PATH');
}

const PYTHON_BIN = resolvePythonBin();

function walkFiles(dir) {
  const results = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkFiles(full));
    } else {
      results.push(full);
    }
  }
  return results;
}

/**
 * Strips `ui:*` keys so schemas can be compiled cleanly by strict AJV.
 */
function toPureJsonSchema(step) {
  const cleanProps = {};
  for (const [key, prop] of Object.entries(step.properties || {})) {
    const copy = {};
    for (const [pk, pv] of Object.entries(prop)) {
      if (!pk.startsWith('ui:')) {
        copy[pk] = pv;
      }
    }
    cleanProps[key] = copy;
  }
  return {
    type: 'object',
    required: step.required || [],
    properties: cleanProps,
  };
}

function validateBothEngines(jsonValidator, rjsfValidator, schema, data) {
  const backendValid = jsonValidator.validate(data, schema).errors.length === 0;
  const rjsfResult = rjsfValidator.rawValidation(schema, data);
  const frontendValid = (rjsfResult.errors || []).length === 0;
  return { backendValid, frontendValid };
}

function runGuardrailChecks(templateDoc, spec) {
  const jsonValidator = new JsonSchemaValidator();
  const rjsfValidator = customizeValidator();

  const step1Schema = toPureJsonSchema(templateDoc.spec.parameters[0]);
  const step3Schema = toPureJsonSchema(templateDoc.spec.parameters[2]);

  const validStep1 = {
    name: spec.sampleValidName,
    description: 'Handles reliable platform workflow operations cleanly.',
    owner: 'group:default/backend-developers',
    environment: 'development',
  };

  for (const name of [spec.sampleValidName, 'a1b', 'svc-' + 'x'.repeat(26)]) {
    const payload = { ...validStep1, name };
    const { backendValid, frontendValid } = validateBothEngines(jsonValidator, rjsfValidator, step1Schema, payload);
    assert.equal(backendValid, true, `${spec.name}: backend rejected ${name}`);
    assert.equal(frontendValid, true, `${spec.name}: rjsf rejected ${name}`);
  }

  for (const reserved of RESERVED_NAMES) {
    const payload = { ...validStep1, name: reserved };
    const { backendValid, frontendValid } = validateBothEngines(jsonValidator, rjsfValidator, step1Schema, payload);
    assert.equal(backendValid, false, `${spec.name}: backend allowed reserved ${reserved}`);
    assert.equal(frontendValid, false, `${spec.name}: rjsf allowed reserved ${reserved}`);
  }

  const invalidStep1Cases = [
    ['short name', { name: 'ab' }],
    ['31-char name', { name: 'a'.repeat(31) }],
    ['uppercase name', { name: 'Orders-api' }],
    ['underscore name', { name: 'orders_api' }],
    ['leading hyphen', { name: '-orders' }],
    ['trailing hyphen', { name: 'orders-' }],
    ['short description', { description: 'too short' }],
    ['201-char description', { description: 'x'.repeat(201) }],
    ['whitespace description', { description: '            ' }],
    ['invalid owner', { owner: 'arbitrary-string' }],
    ['blocked production env', { environment: 'production' }],
  ];
  for (const [label, override] of invalidStep1Cases) {
    const payload = { ...validStep1, ...override };
    const { backendValid, frontendValid } = validateBothEngines(jsonValidator, rjsfValidator, step1Schema, payload);
    assert.equal(backendValid, false, `${spec.name}: backend allowed ${label}`);
    assert.equal(frontendValid, false, `${spec.name}: rjsf allowed ${label}`);
  }

  for (const validRepo of [
    `github.com?owner=tharunadhithyaa&repo=${spec.sampleValidName}`,
    `github.com?repo=${spec.sampleValidName}&owner=tharunadhithyaa`,
  ]) {
    const p3 = { repoUrl: validRepo, repoVisibility: 'private' };
    const { backendValid, frontendValid } = validateBothEngines(jsonValidator, rjsfValidator, step3Schema, p3);
    assert.equal(backendValid, true);
    assert.equal(frontendValid, true);
  }

  const invalidStep3Cases = [
    ['wrong host', { repoUrl: `gitlab.com?owner=tharunadhithyaa&repo=${spec.sampleValidName}`, repoVisibility: 'private' }],
    ['wrong GitHub owner', { repoUrl: `github.com?owner=someone-else&repo=${spec.sampleValidName}`, repoVisibility: 'private' }],
    ['invalid repo name', { repoUrl: 'github.com?owner=tharunadhithyaa&repo=Bad_Repo', repoVisibility: 'private' }],
    ['invalid visibility', { repoUrl: `github.com?owner=tharunadhithyaa&repo=${spec.sampleValidName}`, repoVisibility: 'internal' }],
  ];
  for (const [label, p3] of invalidStep3Cases) {
    const { backendValid, frontendValid } = validateBothEngines(jsonValidator, rjsfValidator, step3Schema, p3);
    assert.equal(backendValid, false, `${spec.name}: backend allowed ${label}`);
    assert.equal(frontendValid, false, `${spec.name}: rjsf allowed ${label}`);
  }
}

async function renderAndVerify(templateAbsPath, templateDoc, spec, renderer, tmpRoot) {
  const fetchStep = templateDoc.spec.steps.find((s) => s.action === 'fetch:template');
  assert.ok(fetchStep, `Missing fetch:template step in ${spec.name}`);

  const publishStep = templateDoc.spec.steps.find((s) => s.action === 'publish:github');
  assert.ok(publishStep, `Missing publish:github step in ${spec.name}`);
  assert.equal(publishStep.input.defaultBranch, 'main');
  assert.equal(publishStep.input.protectDefaultBranch, false);

  const registerStep = templateDoc.spec.steps.find((s) => s.action === 'catalog:register');
  assert.ok(registerStep && registerStep.input.catalogInfoPath === '/catalog-info.yaml');

  const variants = [
    {
      label: 'dev+mon+db',
      params: {
        name: spec.sampleValidName,
        description: 'Handles "core" domain workflow reliably.',
        owner: 'group:default/backend-developers',
        environment: 'development',
        databaseRequired: true,
        monitoringEnabled: true,
        repoUrl: `github.com?owner=tharunadhithyaa&repo=${spec.sampleValidName}`,
        repoVisibility: 'private',
      },
      expectedNs: `${spec.sampleValidName}-dev`,
    },
    {
      label: 'testing+no-mon+no-db',
      params: {
        name: spec.sampleAltName,
        description: 'Processes background verification events cleanly.',
        owner: 'user:default/tharunadhithyaa',
        environment: 'testing',
        databaseRequired: false,
        monitoringEnabled: false,
        repoUrl: `github.com?repo=${spec.sampleAltName}&owner=tharunadhithyaa`,
        repoVisibility: 'public',
      },
      expectedNs: `${spec.sampleAltName}-testing`,
    },
  ];

  const silentLogger = {
    info() {},
    warn() {},
    error(msg) {
      throw new Error(msg);
    },
    debug() {},
    child() {
      return this;
    },
  };

  for (const variant of variants) {
    const outDir = path.join(tmpRoot, `${spec.name}-${variant.label}`);
    fs.mkdirSync(outDir, { recursive: true });

    const stepCtx = renderer.prepareContext({ parameters: variant.params });
    const values = {};
    for (const [k, rawVal] of Object.entries(fetchStep.input.values)) {
      values[k] =
        typeof rawVal === 'string'
          ? renderer.renderValue(rawVal, stepCtx, { coercion: 'json' })
          : rawVal;
    }

    await createTemplateActionHandler({
      ctx: {
        workspacePath: outDir,
        templateInfo: { baseUrl: pathToFileURL(templateAbsPath).href },
        logger: silentLogger,
        input: { ...fetchStep.input, values },
      },
      resolveTemplate: async () => path.resolve(path.dirname(templateAbsPath), fetchStep.input.url),
    });

    const renderedFiles = walkFiles(outDir).map((f) => path.relative(outDir, f).replace(/\\/g, '/'));
    assert.deepEqual([...renderedFiles].sort(), [...spec.expectedFiles].sort());
    assert.ok(!renderedFiles.some((f) => f.endsWith('.njk')), `Unstripped .njk file in ${spec.name}`);

    for (const rel of renderedFiles) {
      const fullPath = path.join(outDir, rel);
      const content = fs.readFileSync(fullPath, 'utf8');
      assert.ok(!content.includes('${{') && !content.includes('{%'), `Unresolved template expression in ${rel}`);

      if (rel === 'package.json') {
        const pkg = JSON.parse(content);
        assert.equal(pkg.name, variant.params.name);
        assert.equal(Boolean(pkg.dependencies['prom-client']), variant.params.monitoringEnabled);
      } else if (rel.endsWith('.yaml') || rel.endsWith('.yml')) {
        const docs = yaml.parseAllDocuments(content);
        for (const doc of docs) {
          assert.equal(doc.errors.length, 0, `Invalid YAML in ${rel}: ${doc.errors[0]?.message}`);
        }
      } else if (rel.endsWith('.js')) {
        execFileSync(process.execPath, ['--check', fullPath], { stdio: 'pipe' });
      } else if (rel.endsWith('.py')) {
        execFileSync(PYTHON_BIN, ['-B', '-m', 'py_compile', fullPath], { stdio: 'pipe' });
      }
    }

    const cat = yaml.parse(fs.readFileSync(path.join(outDir, 'catalog-info.yaml'), 'utf8'));
    assert.equal(cat.metadata.annotations['github.com/project-slug'], `tharunadhithyaa/${variant.params.name}`);
    assert.equal(cat.metadata.annotations['backstage.io/kubernetes-id'], variant.params.name);
    assert.equal(cat.metadata.annotations['backstage.io/kubernetes-namespace'], variant.expectedNs);
    assert.equal(cat.metadata.annotations['devhub.io/language'], spec.language);

    const dep = yaml.parse(fs.readFileSync(path.join(outDir, 'kubernetes/deployment.yaml'), 'utf8'));
    assert.equal(dep.metadata.namespace, variant.expectedNs);
    assert.equal(dep.spec.template.spec.securityContext.runAsNonRoot, true);
    assert.equal(dep.spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation, false);
    assert.equal(dep.spec.template.spec.containers[0].readinessProbe.httpGet.path, '/health');
    assert.equal(dep.spec.template.spec.containers[0].livenessProbe.httpGet.path, '/health');
    const annotations = dep.spec.template.metadata.annotations || {};
    assert.equal(annotations['prometheus.io/scrape'] === 'true', variant.params.monitoringEnabled);
  }
}

async function main() {
  const appConfig = yaml.parse(fs.readFileSync(path.join(BACKSTAGE_DIR, 'app-config.yaml'), 'utf8'));
  const locations = (appConfig.catalog?.locations || []).map((l) => l.target);

  const workflowRenderer = createTemplateRenderer({
    allowRegexExecution: true,
    filters: {
      projectSlug(repoUrl) {
        const u = new URL(`https://${repoUrl}`);
        return `${u.searchParams.get('owner')}/${u.searchParams.get('repo')}`;
      },
    },
  });

  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'devhub-validate-templates-'));
  try {
    for (const spec of TEMPLATE_SPECS) {
      assert.ok(locations.includes(spec.configTarget), `app-config.yaml missing ${spec.configTarget}`);
      const absPath = path.join(REPO_ROOT, spec.relPath);
      const doc = yaml.parse(fs.readFileSync(absPath, 'utf8'));
      const validEntity = await templateEntityV1beta3Validator.check(doc);
      assert.equal(validEntity, true, `Backstage Template v1beta3 schema check failed for ${spec.name}`);

      runGuardrailChecks(doc, spec);
      await renderAndVerify(absPath, doc, spec, workflowRenderer, tmpRoot);
      console.log(`[PASS] ${spec.name}: v1beta3 schema, dual AJV/jsonschema guardrails, and dry-render passed`);
    }
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
