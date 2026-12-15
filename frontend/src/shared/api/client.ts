import axios, { type AxiosError } from 'axios'

const api = axios.create({
  baseURL: '/api/v1',
  withCredentials: true,
})

// Attach access token
api.interceptors.request.use((config) => {
  const token = localStorage.getItem('access_token')
  if (token) {
    config.headers.Authorization = `Bearer ${token}`
  }
  return config
})

let isRefreshing = false
let refreshQueue: Array<{ retry: (token: string) => void; fail: (reason: unknown) => void }> = []

// Silent refresh on 401
api.interceptors.response.use(
  (res) => res,
  async (error: AxiosError) => {
    const original = error.config as any
    // a refused login, code or link is an answer (wrong password or code), not an expired session
    if (error.response?.status === 401 && original && !original._retry && !String(original.url).startsWith('/auth/login') && !String(original.url).startsWith('/auth/link')) {
      original._retry = true

      if (isRefreshing) {
        return new Promise((resolve, reject) => {
          refreshQueue.push({
            retry: (token) => {
              original.headers.Authorization = `Bearer ${token}`
              resolve(api(original))
            },
            fail: reject,
          })
        })
      }

      isRefreshing = true
      try {
        const { data } = await axios.post('/api/v1/auth/refresh', {}, { withCredentials: true })
        const newToken = data.access_token
        localStorage.setItem('access_token', newToken)
        refreshQueue.forEach((q) => q.retry(newToken))
        refreshQueue = []
        original.headers.Authorization = `Bearer ${newToken}`
        return api(original)
      } catch {
        refreshQueue.forEach((q) => q.fail(error))
        refreshQueue = []
        localStorage.removeItem('access_token')
        window.location.href = '/login'
        return Promise.reject(error)
      } finally {
        isRefreshing = false
      }
    }
    return Promise.reject(error)
  }
)

export default api
