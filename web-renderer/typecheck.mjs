import ts from 'typescript';

// Vitest loads plain ArkTS helpers as TypeScript. Use the same sources for
// type checking tests, including extensionless imports between .ets modules.
const config = ts.getParsedCommandLineOfConfigFile('tsconfig.json', {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic: error => { throw new Error(String(error.messageText)); }
});
const host = ts.createCompilerHost(config.options);
function resolveSource(file) {
  if (!file.endsWith('.ts') || ts.sys.fileExists(file)) return file;
  const stem = file.slice(0, -3);
  const ark = stem.endsWith('.ets') ? stem : stem + '.ets';
  return ts.sys.fileExists(ark) ? ark : file;
}
host.fileExists = file => ts.sys.fileExists(resolveSource(file));
host.readFile = file => ts.sys.readFile(resolveSource(file));
const program = ts.createProgram(config.fileNames, config.options, host);
const diagnostics = [...config.errors, ...ts.getPreEmitDiagnostics(program)];
if (diagnostics.length) {
  console.error(ts.formatDiagnostics(diagnostics, host));
  process.exitCode = 1;
}
