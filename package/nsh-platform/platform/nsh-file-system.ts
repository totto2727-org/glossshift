// oxlint-disable-next-line unicorn/prefer-node-protocol -- The official NSH 0.5 host resolves this built-in only through its unprefixed name.
import * as native from 'fs/promises'

import { Predicate, Effect, FileSystem, Layer, Stream } from 'effect'
import type { PlatformError } from 'effect'

import { failure, unsupported } from './errors.ts'
import * as metadata from './metadata.ts'
import * as secureFiles from './secure-files.ts'
import * as tools from './tools.ts'
import type { RunTool } from './tools.ts'

const call = <A>(method: string, path: string, run: () => Promise<A>): Effect.Effect<A, PlatformError.PlatformError> =>
  Effect.tryPromise({ catch: (cause) => failure(method, path, cause), try: run })
const deny = (method: string): Effect.Effect<never, PlatformError.PlatformError> =>
  Effect.fail(unsupported('FileSystem', method))

const nativeType = (value: native.Stats): FileSystem.File.Info['type'] => {
  if (value.isSymbolicLink()) {
    return 'SymbolicLink'
  }
  if (value.isDirectory()) {
    return 'Directory'
  }
  return value.isFile() ? 'File' : 'Unknown'
}

const remove = (
  path: string,
  options?: Readonly<{ recursive?: boolean | undefined; force?: boolean | undefined }>,
): Effect.Effect<void, PlatformError.PlatformError> => {
  const operation = Effect.gen(function* () {
    const entry = yield* call('remove', path, async () => native.lstat(path))
    if (!entry.isDirectory()) {
      return yield* call('remove', path, async () => native.unlink(path))
    }
    if (options?.recursive === true) {
      const entries = yield* call('remove', path, async () => native.readdir(path))
      yield* Effect.forEach(entries, (name) => remove(`${path}/${name}`, options), { discard: true })
    }
    return yield* call('remove', path, async () => native.rmdir(path))
  })
  return options?.force === true
    ? operation.pipe(
        Effect.catchIf(
          (error) => Predicate.isTagged('NotFound')(error.reason),
          () => Effect.void,
        ),
      )
    : operation
}

export type Options = Readonly<{
  coreutils?: string | undefined
  temporaryDirectory?: string | undefined
}>

const modeRadix = 8

const access =
  (runTool: RunTool): FileSystem.FileSystem['access'] =>
  (path, options) =>
    options?.readable === true || options?.writable === true
      ? runTool('test', [
          ...(options.readable === true ? ['-r', path] : ['-e', path]),
          ...(options.writable === true ? ['-a', '-w', path] : []),
        ]).pipe(Effect.asVoid)
      : call('access', path, async () => native.stat(path)).pipe(Effect.asVoid)

const makeDirectory =
  (runTool: RunTool): FileSystem.FileSystem['makeDirectory'] =>
  (path, options) =>
    Predicate.isNotNullish(options?.mode)
      ? runTool('mkdir', [
          ...(options.recursive === true ? ['-p'] : []),
          '-m',
          options.mode.toString(modeRadix),
          '--',
          path,
        ]).pipe(Effect.asVoid)
      : call('makeDirectory', path, async () => native.mkdir(path, { recursive: options?.recursive ?? false }))

const readDirectoryEntries: FileSystem.FileSystem['readDirectoryEntries'] = (path) =>
  call('readDirectoryEntries', path, async () => native.readdir(path)).pipe(
    Effect.flatMap((names) =>
      Effect.forEach(names, (name) => {
        const child = `${path}/${name}`
        return call('readDirectoryEntries', child, async () => native.lstat(child)).pipe(
          Effect.map((entry) => ({ name, type: nativeType(entry) })),
        )
      }),
    ),
  )

const firstOutputCharacter = 0
const stripFinalNul = -1

const readResolvedPath = (output: string): Effect.Effect<string, PlatformError.PlatformError> => {
  const path = output.slice(firstOutputCharacter, stripFinalNul)
  return output.endsWith('\0') && !path.includes('\0')
    ? Effect.succeed(path)
    : Effect.fail(unsupported('FileSystem', 'invalid realpath response'))
}

const realPath =
  (runTool: RunTool): FileSystem.FileSystem['realPath'] =>
  (path) =>
    runTool('realpath', ['--zero', '-e', '--', path]).pipe(Effect.flatMap(readResolvedPath))

export const make = (platformOptions: Options = {}): FileSystem.FileSystem => {
  const runTool = tools.make(platformOptions.coreutils)
  const stat = metadata.make(runTool)
  const secure = secureFiles.make({ runTool, temporaryDirectory: platformOptions.temporaryDirectory })
  return FileSystem.make({
    access: access(runTool),
    chmod: secure.chmod,
    chown: () => deny('chown'),
    copy: () => deny('copy'),
    copyFile: (from, to) => runTool('cp', ['--no-target-directory', '--', from, to]).pipe(Effect.asVoid),
    link: secure.link,
    lstat: (path) => stat(path, false),
    makeDirectory: makeDirectory(runTool),
    makeTempDirectory: (options) => secure.temp(true, options),
    makeTempDirectoryScoped: (options) =>
      Effect.acquireRelease(secure.temp(true, options), (path) =>
        remove(path, { force: true, recursive: true }).pipe(Effect.orDie),
      ),
    makeTempFile: (options) => secure.temp(false, options),
    makeTempFileScoped: (options) =>
      Effect.acquireRelease(secure.temp(false, options), (path) => remove(path, { force: true }).pipe(Effect.orDie)),
    open: () => deny('open'),
    readDirectory: (path, options) =>
      options?.recursive === true
        ? deny('readDirectory recursive')
        : call('readDirectory', path, async () => native.readdir(path)),
    readDirectoryEntries,
    readFile: (path) => call('readFile', path, async () => native.readFile(path)),
    readLink: (path) => call('readLink', path, async () => native.readlink(path)),
    realPath: realPath(runTool),
    remove,
    rename: (from, to) => call('rename', from, async () => native.rename(from, to)),
    stat: (path) => stat(path, true),
    symlink: (from, to) => runTool('ln', ['-s', '-T', '--', from, to]).pipe(Effect.asVoid),
    truncate: () => deny('truncate'),
    utimes: () => deny('utimes'),
    watch: () => Stream.fail(unsupported('FileSystem', 'watch')),
    writeFile: secure.write,
  })
}

export const layer = (options: Options = {}): Layer.Layer<FileSystem.FileSystem> =>
  Layer.succeed(FileSystem.FileSystem, make(options))
