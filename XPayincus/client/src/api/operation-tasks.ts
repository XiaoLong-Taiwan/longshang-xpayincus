export interface OperationTask {
  canRetry: boolean
  id: string
  kind: string
  instanceId: number | null
  name: string
  status: string
  progress: number | string | null
  error: string | null
  errorCode: string | null
  errorDetail: string | null
  errorRequestId: string | null
  errorRetryable: boolean | null
  createdAt: string
  updatedAt: string
}

export interface OperationTaskQuery {
  page: number
  pageSize: number
  status?: string
  kind?: string
  source?: string
  search?: string
}
