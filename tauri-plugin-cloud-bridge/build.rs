fn main() {
    tauri_plugin::Builder::new(&["presentOpenPicker", "syncBackToCloud", "resolveBookmark"])
        .ios_path("ios")
        .build();
}
