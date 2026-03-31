# YouTube Automation SaaS - Project Plan

## Overview
A minimal, fast, and beginner-friendly SaaS web app that automates daily YouTube content creation for faceless channels. The platform generates scripts, fetches media, creates voiceovers, compiles videos, and automates YouTube uploads. 

## Project Type
WEB

## Success Criteria
- [ ] Users can log in and link their YouTube channel via API.
- [ ] The app auto-generates hooks, scripts, highly SEO-optimized titles, and tags.
- [ ] The system dynamically creates a final video (16:9 & 9:16) using ElevenLabs (TTS), Pexels (visuals), and FFmpeg.
- [ ] The dashboard tracks video history, content calendar, and basic performance.

## Tech Stack
Based on your preferences for simplicity and past architecture:
- **Frontend**: React (Vite) + TailwindCSS for a minimal, beginner-friendly UI.
- **Backend**: Node.js + Express (handling AI chaining and media processing).
- **Database & Auth**: Firebase Firestore & Firebase Authentication.
- **Hosting**: Firebase Hosting (Frontend) + Render/Heroku/Railway (Node.js backend, since FFmpeg requires a standard server environment).
- **Core APIs**:
  - OpenAI API (Content & Metadata)
  - ElevenLabs API (Voiceovers)
  - Pexels API (B-Roll / Stock footage)
  - YouTube Data API v3 (Uploads & Scheduling)
- **Video Engine**: FFmpeg (to stitch audio, video, and simple text overlays).

## File Structure

```text
/youtube-automation-saas
├── /frontend
│   ├── /public
│   ├── /src
│   │   ├── /components    # Shared UI (Sidebar, MetricsCard, VideoPreview)
│   │   ├── /pages         # Dashboard, Calendar, Settings, VideoBuilder
│   │   ├── /services      # Auth and API calls to backend
│   │   └── /utils         # Firebase config, brand styles
│   └── package.json
└── /backend
    ├── /src
    │   ├── /controllers   # API route handlers
    │   ├── /routes        # Express route definitions
    │   ├── /services      # OpenAI, ElevenLabs, YouTube, FFmpeg logic
    │   └── /utils         # Error handling, logger
    ├── /tmp               # Temporary processing folder for video files
    └── package.json
```

## Setup & MVP Roadmap (7-14 Days)

### Day 1-2: Foundation & Authentication
- Initialize React (Vite) frontend and Node/Express backend.
- Set up Firebase Auth (Google Sign-in to sync well with YouTube).
- Implement basic generic dashboard UI layout and sidebar.

### Day 3-5: AI Content Generation Pipeline
- Connect OpenAI API in the backend.
- Build the "Generate Idea & Script" endpoint.
- Connect ElevenLabs to transform the script into a TTS audio file.
- Implement UI for script review.

### Day 6-8: Media Retrieval & Compilation (The Core Engine)
- Integrate Pexels API to fetch B-roll clips based on script keywords.
- Build the core FFmpeg generation service in Node.js to stitch Pexels clips + ElevenLabs audio + background music.
- Add subtitles generation using OpenAI Whisper (or an equivalent transcript logic).

### Day 9-11: YouTube API Integration
- Implement YouTube OAuth 2.0 flow for users to connect their channels.
- Build the upload service using the YouTube Data API to handle pushing the rendered FFmpeg output.
- Support uploading as "Private", "Unlisted", or "Public".

### Day 12-14: UI Polish & Dashboard Analytics
- Complete the Video History & Content Calendar UI.
- Add tracking (views/CTR) by fetching periodic statistics from the YouTube API.
- Final bug fixing and style cleanup.

## Phase X: Verification
- [ ] Ensure API keys (OpenAI, Pexels, ElevenLabs) are securely stored in `.env`.
- [ ] Verify FFmpeg handles variable frame rates without crashing.
- [ ] Run Playwright tests on the generation flow.
- [ ] Confirm YouTube API quota usage is optimized.
