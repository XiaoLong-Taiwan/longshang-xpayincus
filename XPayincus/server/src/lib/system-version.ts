import { execFile } from 'child_process'
import { readFile } from 'fs/promises'
import { join, resolve } from 'path'
import { promisify } from 'util'
import { assertManifestCompatibility } from './update-contract.js'

const execFileAsync = promisify(execFile)

export interface VersionMetadata {
  version: string
  gitTag: string | null
  gitCommit: string | null
  buildTime: string | null
  deployedAt: string | null
  changelog: string[]
}

export interface AvailableUpdate {
  version: string
  commit: string | null
  date: string | null
  changelog: string[]
  ota: OtaReleaseInfo
}

export interface UpdateCheckResult {
  releaseStatus: 'failed' | 'invalid' | 'empty' | 'ahead' | 'current' | 'newer'
  updateMode: 'compose' | 'artifact' | 'git'
  current: VersionMetadata
  latest: AvailableUpdate | null
  updates: AvailableUpdate[]
  updateAvailable: boolean
  repositoryAvailable: boolean
  repositoryError: string | null
}

const tagPattern = /^v\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/
export const officialReleaseRepository = 'XiaoLong-Taiwan/longshang-xpayincus'
const previousReleaseRepository = 'XiaoLong-Taiwan/XPayincus'

export interface OtaArtifactInfo {
  name: string
  platform: string
  arch: string
  url: string
  downloadUrl?: string
  sha256: string
  size: number | null
}

export interface OtaReleaseInfo {
  manifestAvailable: boolean
  manifestUrl: string | null
  artifacts: OtaArtifactInfo[]
  error: string | null
}

interface GitHubReleaseAsset {
  name?: string
  url?: string
  size?: number
  browser_download_url?: string
}

interface GitHubReleaseResponse {
  assets?: GitHubReleaseAsset[]
  tag_name?: string
  name?: string
  body?: string
  draft?: boolean
  prerelease?: boolean
  published_at?: string
}

export function getProjectRoot(): string {
  return resolve(process.env.INCUDAL_APP_DIR || process.cwd())
}

export function isValidReleaseTag(value: string): boolean {
  if (!tagPattern.test(value)) return false
  const match = /^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$/.exec(value)
  return match !== null && [match[4], match[5]].every((part, index) => part === undefined ||
    part.split('.').every(identifier => identifier.length > 0 &&
      (index === 1 || !/^\d+$/.test(identifier) || identifier === '0' || !identifier.startsWith('0'))))
}

export function compareReleaseTags(left: string, right: string): number {
  if (!isValidReleaseTag(left) || !isValidReleaseTag(right)) throw new Error('Invalid release tag')
  const parse = (tag: string) => tag.slice(1).split('+')[0]!.split(/-(.*)/s)
  const [leftCore, leftPre] = parse(left)
  const [rightCore, rightPre] = parse(right)
  const compareNumber = (a: string, b: string) => a.length - b.length || (a < b ? -1 : a > b ? 1 : 0)
  const leftParts = leftCore!.split('.')
  const rightParts = rightCore!.split('.')
  for (let index = 0; index < 3; index++) {
    const result = compareNumber(leftParts[index]!, rightParts[index]!)
    if (result) return result
  }
  if (leftPre === rightPre) return 0
  if (leftPre === undefined) return 1
  if (rightPre === undefined) return -1
  const a = leftPre.split('.')
  const b = rightPre.split('.')
  for (let index = 0; index < Math.max(a.length, b.length); index++) {
    if (a[index] === undefined) return -1
    if (b[index] === undefined) return 1
    const x = a[index]!
    const y = b[index]!
    if (x === y) continue
    const nx = /^\d+$/.test(x)
    const ny = /^\d+$/.test(y)
    return nx && ny ? compareNumber(x, y) : nx !== ny ? nx ? -1 : 1 : x < y ? -1 : 1
  }
  return 0
}

async function readJsonFile<T>(path: string): Promise<T | null> {
  try {
    return JSON.parse(await readFile(path, 'utf8')) as T
  } catch {
    return null
  }
}

async function runGit(args: string[], cwd = getProjectRoot()): Promise<string | null> {
  try {
    const { stdout } = await execFileAsync('git', args, {
      cwd,
      timeout: 30000,
      maxBuffer: 1024 * 1024
    })
    return stdout.trim()
  } catch {
    return null
  }
}

export function canonicalReleaseRepository(repository: string): string {
  const lower = repository.toLowerCase()
  return lower === previousReleaseRepository.toLowerCase() || lower === officialReleaseRepository.toLowerCase()
    ? officialReleaseRepository
    : repository
}

function getReleaseRepository(): string {
  const configured = process.env.SYSTEM_UPDATE_RELEASE_REPOSITORY?.trim() ||
    process.env.GITHUB_REPO?.trim() ||
    ''
  return /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(configured)
    ? canonicalReleaseRepository(configured)
    : officialReleaseRepository
}

export function getReleaseToken(): string | null {
  return process.env.SYSTEM_UPDATE_RELEASE_TOKEN ||
    process.env.GITHUB_TOKEN ||
    null
}

function normalizeOtaArtifact(input: unknown): OtaArtifactInfo | null {
  if (!input || typeof input !== 'object') return null
  const value = input as Partial<OtaArtifactInfo>
  const name = typeof value.name === 'string' ? value.name.trim() : ''
  const platform = typeof value.platform === 'string' ? value.platform.trim() : ''
  const arch = typeof value.arch === 'string' ? value.arch.trim() : ''
  const url = typeof value.url === 'string' ? value.url.trim() : ''
  const sha256 = typeof value.sha256 === 'string' ? value.sha256.trim().toLowerCase() : ''
  const size = typeof value.size === 'number' && Number.isSafeInteger(value.size) && value.size >= 0
    ? value.size
    : null

  if (!name || !platform || !arch || !url || !/^[a-f0-9]{64}$/.test(sha256) ||
    (Object.hasOwn(value, 'size') && (size === null || size <= 0))) return null
  return { name, platform, arch, url, sha256, size }
}

/**
 * 判断 URL 是否为可信的 GitHub Release 主机。
 * 仅对可信主机附带 release token，避免被构造的 release JSON 把凭证泄露到攻击者主机。
 */
export function isTrustedReleaseHost(rawUrl: string): boolean {
  try {
    const u = new URL(rawUrl)
    if (u.protocol !== 'https:' || u.username || u.password || (u.port && u.port !== '443')) return false
    const host = u.hostname.toLowerCase()
    return host === 'github.com'
      || host === 'api.github.com'
      || host === 'codeload.github.com'
      || host === 'objects.githubusercontent.com'
      || host.endsWith('.githubusercontent.com')
  } catch {
    return false
  }
}

export async function fetchRelease(url: string, token: string | null = getReleaseToken(), accept?: string, timeoutMs = 120000): Promise<Response> {
  let next = url
  const signal = AbortSignal.timeout(timeoutMs)
  for (let count = 0; count < 6; count++) {
    if (!isTrustedReleaseHost(next)) throw new Error('Untrusted release download URL')
    const headers: Record<string, string> = { 'user-agent': 'xpayincus-online-update' }
    if (accept) headers.accept = accept
    if (token && new URL(next).origin === 'https://api.github.com') headers.authorization = `Bearer ${token}`
    const response = await fetch(next, { headers, redirect: 'manual', signal })
    if ([301, 302, 303, 307, 308].includes(response.status)) {
      const location = response.headers.get('location')
      await response.body?.cancel()
      if (!location) throw new Error('Release redirect missing Location')
      next = new URL(location, next).href
      continue
    }
    return response
  }
  throw new Error('Too many release redirects')
}

export async function readReleaseJson<T>(response: Response): Promise<T> {
  if (!response.body) throw new Error('Empty release JSON')
  const chunks: Uint8Array[] = []
  let total = 0
  for await (const chunk of response.body) {
    total += chunk.byteLength
    if (total > 2 * 1024 * 1024) throw new Error('Release JSON exceeds download limit')
    chunks.push(chunk)
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8')) as T
}

function getAssetDownloadUrl(asset: GitHubReleaseAsset, repository: string): string {
  if (asset.url === undefined) return asset.browser_download_url || ''
  const prefix = `https://api.github.com/repos/${repository}/releases/assets/`
  if (!asset.url.startsWith(prefix) || !/^[1-9]\d*$/.test(asset.url.slice(prefix.length))) {
    throw new Error('Invalid release asset API URL')
  }
  return asset.url
}

async function fetchJson<T>(url: string, stage = 'release metadata', accept?: string): Promise<T> {
  try {
    const response = await fetchRelease(url, getReleaseToken(), accept)
    if (!response.ok) {
      await response.body?.cancel()
      throw new Error(`HTTP ${response.status}`)
    }
    return await readReleaseJson<T>(response)
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error)
    throw new Error(`${stage}: ${message}`)
  }
}

export async function getOtaReleaseInfo(tag: string, currentVersion?: string): Promise<OtaReleaseInfo> {
  const repository = getReleaseRepository()
  const releaseApiUrl = `https://api.github.com/repos/${repository}/releases/tags/${encodeURIComponent(tag)}`

  try {
    if (!isValidReleaseTag(tag)) throw new Error('Invalid release tag')
    const release = await fetchJson<GitHubReleaseResponse>(releaseApiUrl)
    if (release.tag_name !== tag || release.draft || release.prerelease) {
      throw new Error('Release tag/status mismatch')
    }
    const assets = Array.isArray(release.assets) ? release.assets : []
    const namedManifests = assets.filter(asset => asset.name === `xpayincus-panel-${tag}-ota-manifest.json`)
    const manifests = namedManifests.length > 0 ? namedManifests : assets.filter(asset => asset.name === 'ota-manifest.json')
    if (manifests.length > 1) throw new Error('Ambiguous OTA manifest assets')
    const manifestAsset = manifests[0]
    const manifestUrl = manifestAsset?.browser_download_url || null
    if (!manifestUrl) {
      return {
        manifestAvailable: false,
        manifestUrl: null,
        artifacts: [],
        error: 'GitHub Release 未提供 OTA manifest'
      }
    }

    const manifest = await fetchJson<{
      schemaVersion?: unknown
      minimumUpdaterVersion?: unknown
      product?: unknown
      releaseChannel?: unknown
      version?: unknown
      gitTag?: unknown
      artifacts?: unknown
    } | null>(getAssetDownloadUrl(manifestAsset!, repository), 'OTA manifest download', 'application/octet-stream')
    if (!manifest || manifest.schemaVersion !== 1 || manifest.product !== 'xpayincus' ||
      manifest.releaseChannel !== 'unified-v1' || manifest.version !== tag || manifest.gitTag !== tag ||
      !Array.isArray(manifest.artifacts)) {
      throw new Error('OTA manifest schema/product/channel/version/tag mismatch')
    }
    assertManifestCompatibility(manifest, currentVersion ?? (await getCurrentVersionMetadata()).version)
    const panelEntries = manifest.artifacts.filter(input => {
      if (!input || typeof input !== 'object') return false
      const name = (input as { name?: unknown }).name
      return typeof name === 'string' && name.startsWith('xpayincus-panel-')
    })
    const artifacts = panelEntries
      .map(normalizeOtaArtifact)
      .filter((artifact): artifact is OtaArtifactInfo => artifact !== null)
      .filter(artifact => artifact.name === `xpayincus-panel-${tag}-${artifact.platform}-${artifact.arch}.tar.gz` &&
        artifact.platform === 'linux' && ['amd64', 'arm64'].includes(artifact.arch))
    if (artifacts.length === 0 || artifacts.length !== panelEntries.length ||
      new Set(artifacts.map(artifact => artifact.name)).size !== artifacts.length) {
      throw new Error('Missing or ambiguous panel tar artifacts')
    }
    const historicalManifest = repository === officialReleaseRepository && compareReleaseTags(tag, 'v1.0.41') <= 0
    for (const artifact of artifacts) {
      const matchingAssets = assets.filter(asset => asset.name === artifact.name)
      const path = `/releases/download/${tag}/${artifact.name}`
      const expectedUrl = `https://github.com/${repository}${path}`
      const historicalUrl = `https://github.com/${previousReleaseRepository}${path}`
      if (matchingAssets.length !== 1 ||
        matchingAssets[0]?.browser_download_url !== expectedUrl ||
        (artifact.url !== expectedUrl && !(historicalManifest && artifact.url === historicalUrl)) ||
        (artifact.size !== null && matchingAssets[0]?.size !== undefined && artifact.size !== matchingAssets[0]?.size)) {
        throw new Error('Panel artifact does not match release asset')
      }
      if (matchingAssets[0]!.url !== undefined) {
        artifact.downloadUrl = getAssetDownloadUrl(matchingAssets[0]!, repository)
      } else if (artifact.url !== expectedUrl) {
        artifact.downloadUrl = expectedUrl
      }
    }

    return {
      manifestAvailable: artifacts.length > 0,
      manifestUrl,
      artifacts,
      error: artifacts.length > 0 ? null : 'OTA manifest 中没有有效 artifact'
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error)
    return {
      manifestAvailable: false,
      manifestUrl: null,
      artifacts: [],
      error: `读取 GitHub Release OTA manifest 失败: ${message}`
    }
  }
}

export async function isGitRepository(root = getProjectRoot()): Promise<boolean> {
  return (await runGit(['rev-parse', '--is-inside-work-tree'], root)) === 'true'
}

export function getRuntimePlatform(): string {
  return process.platform
}

export function getRuntimeArch(): string {
  if (process.arch === 'x64') return 'amd64'
  if (process.arch === 'arm64') return 'arm64'
  return process.arch
}

export function selectRuntimeArtifact(artifacts: OtaArtifactInfo[], tag?: string): OtaArtifactInfo | null {
  const platform = getRuntimePlatform()
  const arch = getRuntimeArch()
  const matches = artifacts.filter(artifact => {
    if (artifact.platform !== platform || artifact.arch !== arch) return false
    const prefix = 'xpayincus-panel-'
    const suffix = `-${platform}-${arch}.tar.gz`
    if (!artifact.name.startsWith(prefix) || !artifact.name.endsWith(suffix)) return false
    const artifactTag = artifact.name.slice(prefix.length, -suffix.length)
    return isValidReleaseTag(artifactTag) && (tag === undefined || artifactTag === tag)
  })
  return matches.length === 1 ? matches[0]! : null
}

export async function hasUsableOtaArtifact(tag: string, currentVersion?: string): Promise<boolean> {
  if (!isValidReleaseTag(tag)) return false
  try {
    const ota = await getOtaReleaseInfo(tag, currentVersion)
    return ota.manifestAvailable && selectRuntimeArtifact(ota.artifacts, tag) !== null
  } catch {
    return false
  }
}

export async function canApplyUpdate(tag: string, root = getProjectRoot()): Promise<boolean> {
  if (!isValidReleaseTag(tag)) return false
  const current = await getCurrentVersionMetadata(root)
  if (!isValidReleaseTag(current.version) || compareReleaseTags(tag, current.version) <= 0) return false
  if (process.env.SYSTEM_UPDATE_APPLY_MODE?.trim().toLowerCase() === 'git') {
    return await isGitRepository(root)
  }
  if (await hasUsableOtaArtifact(tag, current.version)) return true
  return false
}

export async function getUpdateRejectionReason(tag: string, root = getProjectRoot()): Promise<string> {
  if (!isValidReleaseTag(tag)) return 'Update rejected: invalid target version'
  const current = await getCurrentVersionMetadata(root)
  if (!isValidReleaseTag(current.version) || compareReleaseTags(tag, current.version) <= 0) {
    return 'Update rejected: target must be newer than a valid current release version'
  }
  const ota = await getOtaReleaseInfo(tag, current.version)
  return ota.error || `Update rejected: no unique artifact for ${getRuntimePlatform()}/${getRuntimeArch()}`
}

// 非 Git 部署下的版本发现：改用 GitHub Releases API，语义与 `git tag --list` 一致（只取正式 release tag）。
async function listReleaseTagsFromGitHub(): Promise<GitHubReleaseResponse[] | null> {
  const repository = getReleaseRepository()
  try {
    const releases = await fetchJson<GitHubReleaseResponse[]>(
      `https://api.github.com/repos/${repository}/releases?per_page=30`
    )
    if (!Array.isArray(releases)) return null
    return releases
      .filter(release => !release.draft && !release.prerelease && typeof release.tag_name === 'string' &&
        isValidReleaseTag(release.tag_name))
      .sort((left, right) => compareReleaseTags(right.tag_name!, left.tag_name!))
  } catch {
    return null
  }
}

function normalizeChangelog(input: unknown): string[] {
  if (Array.isArray(input)) {
    return input
      .map(item => String(item).trim())
      .filter(Boolean)
      .slice(0, 50)
  }
  if (typeof input === 'string') {
    return input
      .split(/\r?\n/)
      .map(line => line.replace(/^[-*]\s+/, '').trim())
      .filter(Boolean)
      .slice(0, 50)
  }
  return []
}

async function getPackageVersion(root: string): Promise<string> {
  const pkg = await readJsonFile<{ version?: string }>(join(root, 'package.json'))
  return pkg?.version || '0.0.0'
}

async function readVersionJson(root: string): Promise<Partial<VersionMetadata> | null> {
  return await readJsonFile<Partial<VersionMetadata>>(join(root, 'version.json'))
}

async function getTagChangelog(tag: string, root = getProjectRoot()): Promise<string[]> {
  const message = await runGit(['tag', '-l', tag, '--format=%(contents)'], root)
  const normalized = normalizeChangelog(message)
  if (normalized.length > 0) return normalized

  const log = await runGit(['log', '-1', '--pretty=%s', tag], root)
  return normalizeChangelog(log)
}

export async function getCurrentVersionMetadata(root = getProjectRoot()): Promise<VersionMetadata> {
  const versionJson = await readVersionJson(root)
  const gitTag = await runGit(['describe', '--tags', '--exact-match', 'HEAD'], root)
  const nearestTag = gitTag || await runGit(['describe', '--tags', '--abbrev=0'], root)
  const gitCommit = await runGit(['rev-parse', '--short=12', 'HEAD'], root)
  const packageVersion = await getPackageVersion(root)
  const version = versionJson?.version || gitTag || nearestTag || `v${packageVersion}`

  return {
    version,
    gitTag: versionJson?.gitTag || gitTag || nearestTag,
    gitCommit: versionJson?.gitCommit || gitCommit,
    buildTime: versionJson?.buildTime || null,
    deployedAt: versionJson?.deployedAt || null,
    changelog: normalizeChangelog(versionJson?.changelog).length > 0
      ? normalizeChangelog(versionJson?.changelog)
      : nearestTag ? await getTagChangelog(nearestTag, root) : []
  }
}

async function getTagDate(tag: string, root: string): Promise<string | null> {
  const date = await runGit(['log', '-1', '--format=%cI', tag], root)
  return date || null
}

async function getTagCommit(tag: string, root: string): Promise<string | null> {
  return await runGit(['rev-list', '-n', '1', '--abbrev-commit', '--abbrev=12', tag], root)
}

function releaseStatus(current: string, newest?: string): UpdateCheckResult['releaseStatus'] {
  if (!isValidReleaseTag(current)) return 'invalid'
  if (!newest) return 'empty'
  const order = compareReleaseTags(newest, current)
  return order === 0 ? 'current' : order > 0 ? 'newer' : 'ahead'
}

function failedCheck(current: VersionMetadata, updateMode: UpdateCheckResult['updateMode']): UpdateCheckResult {
  return {
    current, updateMode, releaseStatus: 'failed',
    latest: null, updates: [], updateAvailable: false,
    repositoryAvailable: false,
    repositoryError: updateMode === 'git' ? 'Failed to fetch Git release tags.' : 'Failed to query GitHub Releases.'
  }
}

async function checkForUpdatesWithoutGit(current: VersionMetadata, compose: boolean): Promise<UpdateCheckResult> {
  const releases = await listReleaseTagsFromGitHub()
  const updateMode = compose ? 'compose' : 'artifact'
  if (!releases) return failedCheck(current, updateMode)
  const byTag = new Map(releases.map(release => [release.tag_name!, release]))
  const candidates = [...byTag.keys()]
  const buildAvailableUpdate = async (tag: string): Promise<AvailableUpdate> => {
    const release = byTag.get(tag)!
    return {
      version: tag,
      commit: null,
      date: release.published_at ?? null,
      changelog: normalizeChangelog(release.body),
      // Compose uses the host-side updater. Do not probe native archives for it.
      ota: compose
        ? { manifestAvailable: false, manifestUrl: null, artifacts: [], error: null }
        : await getOtaReleaseInfo(tag, current.version)
    }
  }
  let latest: AvailableUpdate | null = null
  const updates: AvailableUpdate[] = []

  for (const tag of candidates) {
    if (!isValidReleaseTag(current.version) || compareReleaseTags(tag, current.version) < 0) continue
    const update = await buildAvailableUpdate(tag)
    latest ??= update
    if (!compose) {
      if (!update.ota.manifestAvailable) {
        continue
      }
      if (!selectRuntimeArtifact(update.ota.artifacts, tag)) continue
    }
    if (compareReleaseTags(tag, current.version) > 0) updates.push(update)
  }

  return {
    current,
    updateMode,
    releaseStatus: releaseStatus(current.version, candidates[0]),
    latest,
    updates,
    updateAvailable: updates.length > 0,
    repositoryAvailable: true,
    repositoryError: null
  }
}

export async function checkForUpdates(root = getProjectRoot()): Promise<UpdateCheckResult> {
  const current = await getCurrentVersionMetadata(root)
  const compose = process.env.INCUDAL_CONTAINER_DEPLOYMENT === 'true'
  if (compose || process.env.SYSTEM_UPDATE_APPLY_MODE?.trim().toLowerCase() !== 'git') {
    return await checkForUpdatesWithoutGit(current, compose)
  }
  if (!(await isGitRepository(root)) || await runGit(['fetch', '--tags', '--quiet'], root) === null) {
    return failedCheck(current, 'git')
  }
  const tagOutput = await runGit(['tag', '--list', 'v*', '--sort=-v:refname'], root)
  if (tagOutput === null) return failedCheck(current, 'git')
  const tags = tagOutput
    .split(/\r?\n/)
    .map(tag => tag.trim())
    .filter(tag => isValidReleaseTag(tag))
    .sort((left, right) => compareReleaseTags(right, left))
    .slice(0, 30)

  const buildAvailableUpdate = async (tag: string): Promise<AvailableUpdate> => ({
    version: tag,
    commit: await getTagCommit(tag, root),
    date: await getTagDate(tag, root),
    changelog: await getTagChangelog(tag, root),
    ota: await getOtaReleaseInfo(tag, current.version)
  })
  let latest: AvailableUpdate | null = null
  const updates: AvailableUpdate[] = []

  for (const tag of tags) {
    if (!isValidReleaseTag(current.version) || compareReleaseTags(tag, current.version) < 0) continue
    const update = await buildAvailableUpdate(tag)
    latest ??= update
    if (compareReleaseTags(tag, current.version) > 0) updates.push(update)
  }

  return {
    current,
    updateMode: 'git',
    releaseStatus: releaseStatus(current.version, tags[0]),
    latest,
    updates,
    updateAvailable: updates.length > 0,
    repositoryAvailable: true,
    repositoryError: null
  }
}
