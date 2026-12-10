import { useEffect, useState } from 'react'

function App() {
  const [health, setHealth] = useState('Loading /api/health…')

  useEffect(() => {
    fetch('/api/health')
      .then((response) => response.json())
      .then((json) => setHealth(JSON.stringify(json, null, 2)))
      .catch((error: Error) => setHealth(`Backend unreachable: ${error.message}`))
  }, [])

  return (
    <main>
      <h1>forum-echo</h1>
      <h2>Backend health</h2>
      <pre>{health}</pre>
    </main>
  )
}

export default App
