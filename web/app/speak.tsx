"use client";

import { useEffect, useState } from "react";

// Reads the warning line aloud with the browser's own voice, only when asked. Hidden where speech is unavailable.
export function Speak({text}: {text: string}) {
  const [ready, setReady] = useState(false);
  const [speaking, setSpeaking] = useState(false);
  useEffect(() => setReady(typeof window !== "undefined" && "speechSynthesis" in window), []);

  function say() {
    const synth = window.speechSynthesis;
    if (speaking) { synth.cancel(); setSpeaking(false); return; }
    const line = new SpeechSynthesisUtterance(text);
    line.lang = "en-US";
    line.onend = line.onerror = () => setSpeaking(false);
    synth.cancel();
    synth.speak(line);
    setSpeaking(true);
  }

  return <button type="button" className="button quiet speak" hidden={!ready} onClick={say} aria-pressed={speaking}>
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/></svg>
    {speaking ? "Stop" : "Hear it in your browser’s voice"}
  </button>;
}
