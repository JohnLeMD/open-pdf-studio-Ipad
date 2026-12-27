use tauri::{
    plugin::{Builder, PluginHandle, TauriPlugin},
    Manager, Runtime,
};

pub struct CloudBridge<R: Runtime>(pub PluginHandle<R>);

pub trait CloudBridgeExt<R: Runtime> {
    fn cloud_bridge(&self) -> &CloudBridge<R>;
}

impl<R: Runtime, T: Manager<R>> CloudBridgeExt<R> for T {
    fn cloud_bridge(&self) -> &CloudBridge<R> {
        self.state::<CloudBridge<R>>().inner()
    }
}

pub fn init<R: Runtime>() -> TauriPlugin<R> {
    Builder::new("cloud-bridge")
        .setup(|app, api| {
            #[cfg(target_os = "ios")]
            {
                let handle = api.register_ios_plugin(init_plugin_cloud_bridge)?;
                app.manage(CloudBridge(handle));
            }
            Ok(())
        })
        .build()
}

#[cfg(target_os = "ios")]
tauri::ios_plugin_binding!(init_plugin_cloud_bridge);
