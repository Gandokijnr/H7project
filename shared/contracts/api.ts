export interface ApiSuccess<T> {
  data: T
  requestId: string
}

export interface ApiFailure {
  error: { code: string; message: string }
  requestId: string
}
