<template>
  <div class="online" v-loading="loading">
    <div class="bar">
      <span class="t">在线终端管理</span>
      <span class="tip">数据来自 RADIUS 计费会话（sys_online_session）</span>
    </div>
    <div class="filters">
      <el-input v-model="f.username" placeholder="用户" clearable style="width:160px" @keyup.enter="reload" />
      <el-input v-model="f.mac" placeholder="完整 MAC（精确）" clearable style="width:180px" @keyup.enter="reload" />
      <el-input v-model="f.ip" placeholder="完整终端 IP（精确）" clearable style="width:180px" @keyup.enter="reload" />
      <el-button :icon="Search" type="primary" @click="reload">查询</el-button>
      <el-button :icon="Refresh" @click="reset">重置</el-button>
    </div>
    <el-table :data="list" border>
      <el-table-column prop="acctSessionId" label="会话ID" min-width="160" show-overflow-tooltip />
      <el-table-column prop="username" label="用户" width="120" show-overflow-tooltip />
      <el-table-column prop="mac" label="MAC" width="150" />
      <el-table-column label="NAS IP / 名称" min-width="150" show-overflow-tooltip>
        <template #default="{ row }">
          <div>{{ row.nasIp || '-' }}</div>
          <div v-if="row.nasName" class="sub">{{ row.nasName }}</div>
        </template>
      </el-table-column>
      <el-table-column prop="framedIp" label="终端IP" width="130" />
      <el-table-column prop="ssid" label="SSID" width="120" show-overflow-tooltip />
      <el-table-column prop="vlanId" label="VLAN" width="70" />
      <el-table-column label="上线时间" width="150">
        <template #default="{ row }">{{ fmt(row.startTime) }}</template>
      </el-table-column>
      <el-table-column label="在线时长" width="110">
        <template #default="{ row }">{{ duration(row.startTime) }}</template>
      </el-table-column>
      <el-table-column label="操作" width="110" fixed="right">
        <template #default="{ row }">
          <el-popconfirm title="确认强制该终端下线？" @confirm="offline(row)">
            <template #reference><el-button size="small" type="danger" link>强制下线</el-button></template>
          </el-popconfirm>
        </template>
      </el-table-column>
    </el-table>
    <div class="pg">
      <el-pagination background layout="total, prev, pager, next" :total="total" :current-page="page" :page-size="size" @current-change="onPage" />
    </div>
  </div>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from 'vue'
import { ElMessage } from 'element-plus'
import { Refresh, Search } from '@element-plus/icons-vue'
import { onlineList, onlineDelete } from '../api/auth'
import { fmtTime } from '../utils/format'

const list = ref([]); const total = ref(0); const page = ref(1); const size = ref(20)
const loading = ref(false)
const f = ref({ username: '', mac: '', ip: '' })
const cursors = new Map()
const fmt = fmtTime
let timer = null

async function load() {
  loading.value = true
  try {
    const params = { page: page.value, size: size.value }
    const lastId = cursors.get(page.value)
    if (lastId) params.lastId = lastId
    if (f.value.username) params.username = f.value.username
    if (f.value.mac) params.mac = f.value.mac
    if (f.value.ip) params.ip = f.value.ip
    const r = await onlineList(params)
    list.value = r.data.list; total.value = r.data.total
    if (r.data.nextLastId) cursors.set(page.value + 1, r.data.nextLastId)
  } finally { loading.value = false }
}
/** 由上线时间推算在线时长（如 2天3时 / 3时12分 / 5分）。 */
function duration(start) {
  if (!start) return '—'
  const t = new Date(String(start).replace(' ', 'T')).getTime()
  if (isNaN(t)) return '—'
  let s = Math.floor((Date.now() - t) / 1000)
  if (s < 0) s = 0
  const d = Math.floor(s / 86400); s %= 86400
  const h = Math.floor(s / 3600); s %= 3600
  const m = Math.floor(s / 60)
  if (d > 0) return d + '天' + h + '时'
  if (h > 0) return h + '时' + m + '分'
  return Math.max(1, m) + '分'
}
async function offline(row) {
  await onlineDelete(row.id)
  ElMessage.success('已下线')
  load()
}
function reload() { page.value = 1; cursors.clear(); load() }
function reset() { f.value = { username: '', mac: '', ip: '' }; reload() }
function onPage(p) { page.value = p; load() }
onMounted(() => { load(); timer = setInterval(load, 30000) })
onUnmounted(() => { if (timer) clearInterval(timer) })
</script>

<style scoped>
.online { background: #fff; border-radius: 8px; padding: 16px; }
.bar { display: flex; align-items: center; gap: 12px; margin-bottom: 12px; }
.filters { display: flex; gap: 8px; align-items: center; margin-bottom: 12px; flex-wrap: wrap; }
.bar .t { font-weight: 600; }
.tip { color: #909399; font-size: 12px; flex: 1; }
.sub { color: #909399; font-size: 12px; }
.pg { margin-top: 12px; display: flex; justify-content: flex-end; }
</style>
