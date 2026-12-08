# Plant Life

An iOS app for 2nd–5th graders. Students photograph real plants, which are identified with Google's Gemini model. Then they grow the plants in a virtual garden (desert bed, sunny bed and shady corner) and keep a journal about each one. Classes and shared classroom gardens are synced with Firebase.

## Requirements

- A Mac with **Xcode 27** or later. The app targets **iOS 27.0**.
- An iPhone/iPad simulator, or a physical device running iOS 27+. Use a physical device if you want to test the camera, because the simulator has none.
- A **Google AI Studio API key** for plant identification (free tier works).
- Internet access, for the Gemini API, Firebase, and the first Swift Package fetch.

## Setup

### 1. Clone and open the project

```bash
git clone git@github.com:jyjang2141/plantlife.git
cd plantlife
open plantlife.xcodeproj
```

Xcode resolves the Swift Package dependency (`firebase-ios-sdk`, for FirebaseAuth and FirebaseFirestore) automatically the first time you open the project. If it doesn't, choose **File ▸ Packages ▸ Resolve Package Versions**.

### 2. Add your Gemini API key

1. Get a key at <https://aistudio.google.com/apikey>.
2. Open `plantlife/Discover/Secret.swift`. The committed copy is empty. Give it this content:

   ```swift
   enum Secret {
       static let geminiAPIKey = "PASTE_YOUR_KEY_HERE"
   }
   ```

3. Replace `PASTE_YOUR_KEY_HERE` with your key.

### 3. Signing

In Xcode, select the **plantlife** target ▸ **Signing & Capabilities**. Set **Team** to your own Apple ID or team. If Xcode says the bundle identifier isn't available, change the bundle identifier to something unique, such as `com.yourname.plantlife`.

You only need this step to run on a physical device. The simulator works without changing it.

## Run

1. Choose the **plantlife** scheme and a destination from the toolbar, such as an iPad simulator or your connected device.
2. Press **⌘R**, or the ▶ button.

On a physical device:
- Allow camera access when you're asked.
- Turn on Developer Mode the first time you run the app (**Settings ▸ Privacy & Security ▸ Developer Mode**).
- If iOS says the developer isn't trusted, trust your developer certificate under **Settings ▸ General ▸ VPN & Device Management**.

## Project layout

```
plantlife/
├── App/         App entry point, home screen, theme, classroom and Firebase services
├── Discover/    Camera, Gemini plant identification, results screen, Secret.swift
├── Garden/      Virtual garden, beds, plant art, bugs, audio
├── Journal/     Journal entries and prompts
├── Tutorial/    First-run tutorial overlay
├── Models/      Plant, species and journal data models
├── Sounds/      Ambient and bug sound effects (.mp3)
└── Assets.xcassets
firestore.rules  Firestore security rules
```