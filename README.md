# Ping ⚡️

[![Flutter](https://img.shields.io/badge/Flutter-3.11+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Riverpod](https://img.shields.io/badge/State-Riverpod-001F3F?logo=dart&logoColor=white)](https://riverpod.dev)
[![Firebase](https://img.shields.io/badge/Backend-Firebase-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**Ping** is a privacy-first, ephemeral 1:1 chat application designed for fast, secure, and meaningful interactions. Built with Flutter and powered by Firebase, it features "Burning Rooms" and "Anonymous Matching" to redefine modern communication.

---

## 🚀 Key Features

### 1. Flash Chats (Burning Rooms) 🔥
Ephemeral messaging rooms that automatically "burn" (delete) after a period of inactivity. 
- **Real-time Presence**: Track when your partner is active in the room.
- **Inactivity Timers**: Smart burnout logic to ensure no data lingers.
- **Persistence Toggle**: Option to "Keep" chats and transition them to permanent status.

### 2. Anonymous Matching & Lobby 👤
Connect with others without revealing your identity.
- **Anonymous Lobby**: A sophisticated queue system for finding chat partners based on "vibes."
- **Secret Identities**: Unique pseudonyms (e.g., *Mystic Cat*, *Cyber Wolf*) to protect user privacy.
- **Dynamic Themes**: UI transitions that reflect the state of anonymity.

### 3. Identity Stand-off (Mask Drop) 🎭
A high-stakes, mutual reveal mechanic to transition from anonymous to identified chat.
- **Simultaneous Mutual Reveal**: Both users must hold the "Reveal" button simultaneously to drop their masks.
- **Progressive Haptics**: Integrated Taptic Engine feedback that intensifies as the reveal progress approaches 100%.
- **Shatter Animation**: A dramatic, custom-built "glass shatter" effect when identities are finally revealed.
- **Hint & Drop**: Pre-reveal minigame where users exchange hints or answer personal questions to build trust before the final reveal.

### 4. Flare (Global Broadcasts) ⚡️
A high-engagement matching system where users can "shoot" ephemeral messages into a global lobby.
- **Broadcasting Overlay**: Custom animations and countdown rings for active flares.
- **Instant Catch**: Real-time notification and transition when someone "catches" your flare.
- **Vibrant UI**: Dynamic, color-coded themes based on the flare's "vibe."

### 5. Real-Time Engine & Presence 📡
- **Sub-second Latency**: Built on Firestore and Firebase Realtime Database for instant message delivery.
- **Presence Tracking**: Global and room-level user status (Online/Offline/Typing) with robust heartbeat logic.
- **Offline Sync**: Automatic message queuing and delivery once connectivity is restored.

### 6. Privacy & Security 🛡️
- **Screen Protection**: Built-in detection and protection against screenshots and screen recording.
- **Secret Identities**: Unique pseudonyms used during anonymous sessions to protect user privacy.
- **Data Ephemerality**: Automatic server-side cleanup of expired rooms and messages.

### 7. Premium UI/UX ✨
- **Glassmorphism Design**: Modern, translucent UI elements for a premium, high-end feel.
- **Micro-Animations**: Powered by `flutter_animate` for smooth transitions and interactive feedback.
- **Custom Design System**: A unified theme engine supporting complex state-based UI changes and dark mode.
- **Haptic Integration**: Precise tactile feedback for key interactions (taps, sends, and catches).

### 8. Advanced Utilities 🛠️
- **PDF Export**: Generate professional PDF reports of chat histories or data summaries.
- **Deep Linking**: Seamless navigation and room invites via `app_links` and `share_plus`.
- **Rich Media**: Support for image sharing, profile customization, and more.

---

## 🛠 Tech Stack & Architecture

### Frontend
- **Framework**: [Flutter](https://flutter.dev) (v3.11+) - High-performance cross-platform development.
- **State Management**: [Riverpod](https://riverpod.dev/) - Utilizing `@riverpod` code generation for type-safe, optimized state handling.
- **Navigation**: [GoRouter](https://pub.dev/packages/go_router) - Declarative routing with deep link support.
- **Animations**: [Flutter Animate](https://pub.dev/packages/flutter_animate) & Custom `AnimationController` implementations.

### Backend (Firebase Ecosystem)
- **Authentication**: Secure phone/email-based login via [Firebase Auth](https://firebase.google.com/docs/auth).
- **Primary Database**: [Cloud Firestore](https://firebase.google.com/docs/firestore) for structured, persistent data.
- **Presence & Signals**: [Firebase Realtime Database](https://firebase.google.com/docs/database) for ultra-low latency presence and typing indicators.
- **Storage**: [Firebase Storage](https://firebase.google.com/docs/storage) for user avatars and shared media.

### Infrastructure & Patterns
- **Architecture**: **MVVM (Model-View-ViewModel)** with a Repository pattern for clean data abstraction.
- **Code Generation**: Leverages `build_runner`, `riverpod_generator`, and `json_serializable` for a robust, boilerplate-free codebase.
- **Connectivity**: Real-time internet monitoring via `connectivity_plus`.

---

## 🏗 Architecture

The project follows a modern **MVVM (Model-View-ViewModel)** pattern enhanced by **Riverpod** for dependency injection and state management.

- **Views**: UI components and screens.
- **ViewModels/Providers**: Logic and state management using `@riverpod`.
- **Repositories**: Data abstraction layer.
- **Services**: Low-level integrations (Firebase, Notifications, PDF, etc.).

---

## 📸 Screenshots

<p align="center">
  <table border="0">
    <tr>
      <td><img src="assets/screenshots/HomeScreen.png" width="200" alt="Home Screen"></td>
      <td><img src="assets/screenshots/AnonLobby.png" width="200" alt="Anonymous Lobby"></td>
      <td><img src="assets/screenshots/AnonChat.png" width="200" alt="Anonymous Chat"></td>
    </tr>
    <tr>
      <td align="center"><b>Home & Profile</b></td>
      <td align="center"><b>Anonymous Lobby</b></td>
      <td align="center"><b>Anonymous Chat</b></td>
    </tr>
    <tr>
      <td><img src="assets/screenshots/FlareBroadbast.png" width="200" alt="Flare Broadcast"></td>
      <td><img src="assets/screenshots/FlashChat.png" width="200" alt="Flash Chat"></td>
      <td><img src="assets/screenshots/RevealIdentity.png" width="200" alt="Identity Reveal"></td>
    </tr>
    <tr>
      <td align="center"><b>Flare Broadcast</b></td>
      <td align="center"><b>Flash Chat (Burning)</b></td>
      <td align="center"><b>Identity Standoff</b></td>
    </tr>
    <tr>
      <td><img src="assets/screenshots/FriendList.png" width="200" alt="Friend List"></td>
      <td><img src="assets/screenshots/Search.png" width="200" alt="Search"></td>
      <td><img src="assets/screenshots/FlashVibe.png" width="200" alt="Flash Vibe"></td>
    </tr>
    <tr>
      <td align="center"><b>Social & Friends</b></td>
      <td align="center"><b>Discovery</b></td>
      <td align="center"><b>Custom Themes</b></td>
    </tr>
  </table>
</p>


---

## 🏁 Getting Started

### Prerequisites
- Flutter SDK installed.
- Firebase project configured.

### Installation
1. Clone the repository:
   ```bash
   git clone https://github.com/your-username/ping.git
   ```
2. Install dependencies:
   ```bash
   flutter pub get
   ```
3. Run the build runner (for Riverpod code gen):
   ```bash
   dart run build_runner build
   ```
4. Run the app:
   ```bash
   flutter run
   ```

---

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
