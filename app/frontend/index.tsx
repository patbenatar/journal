import { createRoot } from "react-dom/client"
import { App } from "./App"
import { syncPhase } from "./lib/timeOfDay"

syncPhase()

createRoot(document.getElementById("root")!).render(<App />)
