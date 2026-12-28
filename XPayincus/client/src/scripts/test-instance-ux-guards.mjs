import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import ts from 'typescript'
import { compileScript, compileTemplate, parse } from 'vue/compiler-sfc'

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8')
function load(source, imports = {}, globals = {}) {
  const exports = {}
  const code = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText
  runInNewContext(code, { exports, require: name => imports[name], ...globals })
  return exports
}

const formatting = load(read('../utils/formatters.ts'))
const { instancePowerStatus, verifiedPreview, billingGroups, billingOutcomes, publicIPv4, publicIPv6 } =
  load(read('../utils/instanceUX.ts'), { './formatters': formatting })
const t = key => key
assert.equal(instancePowerStatus(undefined, t).label, 'instanceUX.unknown')
assert.equal(instancePowerStatus('offline', t).label, 'instanceUX.offline')
assert.equal(instancePowerStatus('STOPPING', t).label, 'instance.status.stopping')
assert.equal(instancePowerStatus('STOPPED', t).label, 'instance.status.stopped')
assert.equal(instancePowerStatus('stopped', t, true).label, 'instanceUX.pending')
assert.equal(publicIPv4({ network_mode: 'nat', ipv4: '10.0.0.1' }), null)
assert.equal(publicIPv4({ network_mode: 'nat', nat_public_ip: '192.0.2.1' }), '192.0.2.1')
assert.equal(publicIPv6({ network_mode: 'nat_ipv6_nat', host_ipv6_address: '2001:db8::1' }), '2001:db8::1')

assert(verifiedPreview([2, 4], [{ id: 4 }, { id: 2 }]))
assert(!verifiedPreview([2, 4], [{ id: 2 }, { id: 2 }]))
assert(!verifiedPreview([2, 4], [{ id: 2 }, { id: 9 }]))
assert(!verifiedPreview([2, 4], [{ id: 2 }]))
assert(!verifiedPreview([2, 2], [{ id: 2 }]))
const ids = Array.from({ length: 203 }, (_, i) => i + 1)
assert.equal(billingGroups(ids).map(group => group.length).join(','), '100,100,3')
assert.equal(billingGroups(ids).flat().join(','), ids.join(','))
const mixed = billingOutcomes([2, 4, 6], [
  { id: 4, success: true }, { id: 6, success: false, skipped: true }, { id: 2, success: false }
])
assert.equal(mixed.map(row => row.status).join(','), 'failed,succeeded,skipped')
assert.equal(mixed.filter(row => row.status === 'failed').map(row => row.id).join(','), '2')
assert(billingOutcomes([2, 4], [{ id: 2, success: false }]).every(row => row.status === 'unknown'))

const { metricPath, metricAverage, monitoringValue } = load(read('../utils/monitoringReadings.ts'))
const time = n => new Date(n * 60000).toISOString()
const sample = (n, avg) => ({
  from: time(n), to: time(n + 1), metrics: { rxBytesPerSecond: { avg, coverage: 1, count: 1 } }
})
const missing = sample(2, 8)
missing.metrics.rxBytesPerSecond.coverage = 0
const trend = { from: time(0), to: time(4), buckets: [sample(0, 0), sample(1, 100), missing, sample(3, 20)] }
assert.equal(metricAverage(missing, 'rxBytesPerSecond'), undefined)
const chart = metricPath(trend, 'rxBytesPerSecond')
assert(chart.gaps)
assert.equal(chart.path.match(/[ML]/g).join(''), 'MLM')
assert.equal(monitoringValue(null, 'rxBytesPerSecond', 'en'), '—')
assert.equal(monitoringValue(0, 'rxBytesPerSecond', 'en'), '0 B/s')
assert.equal(monitoringValue(1024, 'rxBytesPerSecond', 'en'), '1 KiB/s')

const list = read('../views/InstancesView.vue')
assert.match(list, /isAdminEntry \? 'admin-tasks' : 'tasks'/)
assert.doesNotMatch(list, /to="\/tasks"/)
assert.match(list, /task.instanceId !== Number\(id\) \|\| task.id !== taskId/)
const create = read('../views/InstanceCreateView.vue')
const stepper = read('../components/instances/InstancePurchaseStepper.vue')
assert.match(create, /<form[^>]*@submit\.prevent(?![=])/)
assert.equal(create.match(/@submit="handleSubmit"/g).length, 1)
assert.doesNotMatch(stepper, /type="submit"/)
assert.match(create, /if \(activeStep\.value !== 4\) return/)
assert.match(create, /if \(submitting\.value \|\| !canSubmit\.value/)
const submit = create.slice(create.indexOf('async function handleSubmit()'))
assert(submit.indexOf('submitting.value = true') < submit.indexOf('await getCreateTurnstileToken()'))

const terminalPage = read('../views/TerminalView.vue')
const resize = terminalPage.slice(terminalPage.indexOf('function handleResize()'), terminalPage.indexOf('function cancelResize()'))
for (const [width, height, keyboard, accessory] of [[667, 375, 0, 44], [844, 390, 165, 44], [1024, 600, 0, 0]]) {
  const wrapper = { offsetHeight: height, clientHeight: height - 2, clientTop: 1, querySelector: () => ({ offsetHeight: accessory }) }
  const area = { parentElement: wrapper, getBoundingClientRect: () => ({ top: 82, bottom: 144 }) }
  const terminalMaxHeight = {}
  const layout = load('let resizeFrame;\n' + resize + '\nexport { handleResize }', {}, {
    document: { fullscreenElement: wrapper }, window: { visualViewport: { width, height: height - keyboard, offsetTop: 0 } },
    viewActive: true, requestAnimationFrame: callback => callback(), terminalAreaRef: { value: area }, terminalMaxHeight,
    nextTick: async () => {}, activeTab: {}
  })
  layout.handleResize()
  assert.equal(terminalMaxHeight.value, height - keyboard - 82 - accessory - 1)
}
assert.match(terminalPage, /watch\(\[showAccessory, activeTabId/)
const session = read('../components/terminal/TerminalSessionBar.vue')
const sent = []
const socket = () => ({ readyState: 1, send: value => sent.push(value) })
const props = { tab: { id: 'A', status: 'connected', ws: socket(), terminal: { paste: value => sent.push(value) } } }
const code = session.slice(session.indexOf('let pending:'), session.indexOf('async function copy()'))
const bar = load(code + '\nexport { paste, confirmSend, cancel }', {}, {
  WebSocket: { OPEN: 1 }, props, preview: {}, previewDialog: {}, watch() {}, onBeforeUnmount() {}, onDeactivated() {}
})
await bar.paste('line 1\nline 2')
assert.equal(sent.length, 0)
bar.cancel()
bar.confirmSend()
assert.equal(sent.length, 0)
await bar.paste('line 1\nline 2')
props.tab.id = 'B'
bar.confirmSend()
assert.equal(sent.length, 0)
await bar.paste('line 1\nline 2')
props.tab.ws = socket()
bar.confirmSend()
assert.equal(sent.length, 0)
await bar.paste('line 1\nline 2')
bar.confirmSend()
bar.confirmSend()
assert.deepEqual(sent, ['line 1\nline 2'])
props.tab.status = 'disconnected'
await bar.paste('single')
assert.equal(sent.length, 1)

const components = [
  'views/InstanceCreateView', 'views/InstanceDetailView', 'views/InstancesView', 'views/TerminalView', 'views/HostStatusView',
  'components/instances/InstancePurchaseStepper', 'components/instances/RecoveryPoint',
  'components/instances/MonitoringReading', 'components/instances/InstanceMonitoringPanel', 'components/host/AgentMonitoringPanel',
  'components/instance/InstanceInfoTab', 'components/instance/HostSelector', 'components/instance/PlanSelector',
  'components/instance/TerminalAccessoryBar', 'components/instance/TerminalModal', 'components/terminal/TerminalSessionBar',
  'components/instance/modals/TransferModal', 'components/SnapshotManager', 'components/BackupManager',
  'components/TermsOfServiceModal'
]
for (const component of components) {
  const filename = component + '.vue'
  const { errors, descriptor } = parse(read('../' + filename), { filename })
  assert.deepEqual(errors, [], filename)
  const { bindings } = compileScript(descriptor, { id: filename })
  const template = compileTemplate({
    id: filename, filename, source: descriptor.template.content, compilerOptions: { bindingMetadata: bindings, isTS: true }
  })
  assert.deepEqual(template.errors, [], filename)
}
console.log('Instance purchase, selection, power, monitoring, paste and Vue compilation checks passed.')
