import { defaultModel, loadConfig } from '@glossshift/runtime/config'
import type { LocalConfig, TranslationError } from '@glossshift/runtime/config'
import { ConfigProvider, Effect, FileSystem, Path, Predicate } from 'effect'

export const config: LocalConfig = {
  cacheDirectory: '/synthetic/cache',
  contextSize: 2048,
  maxTokens: 512,
  model: defaultModel,
  sourceLanguage: 'auto',
}

export const runTestEffect = async <A, E>(program: Effect.Effect<A, E>): Promise<A> =>
  // oxlint-disable-next-line rules/no-effect-runtime-run -- This is the boundary where the test runner executes the Effect program.
  Effect.runPromise(program)

export const loadFixtureConfig = (
  file?: unknown,
  // oxlint-disable-next-line rules/no-empty-object -- ConfigProvider.fromEnv takes an environment dictionary that defaults to empty in tests.
  env: Record<string, string> = {},
): Effect.Effect<LocalConfig, TranslationError> =>
  loadConfig.pipe(
    // oxlint-disable-next-line rules/no-effect-provide -- The test harness provides scoped test layers and service stubs.
    Effect.provideService(
      FileSystem.FileSystem,
      FileSystem.makeNoop({
        // oxlint-disable-next-line rules/prefer-is-nullish -- A null fixture represents a present file containing invalid JSON configuration.
        exists: () => Effect.succeed(!Predicate.isUndefined(file)),
        readFileString: () => Effect.succeed(JSON.stringify(file)),
      }),
    ),
    // oxlint-disable-next-line rules/no-effect-provide -- The test harness provides scoped test layers and service stubs.
    Effect.provideService(
      ConfigProvider.ConfigProvider,
      ConfigProvider.fromEnvRecord({ HOME: '/synthetic/home', ...env }),
    ),
    // oxlint-disable-next-line rules/no-effect-provide -- The test harness provides scoped test layers and service stubs.
    Effect.provide(Path.layer),
  )
