// No console window behind the app on Windows.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod engine;

use engine::{Engine, Outcome, View};
use std::collections::HashMap;
use std::sync::Arc;
use std::thread;
use std::time::Duration;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State, WebviewWindow, WindowEvent};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_opener::OpenerExt;

const BACKGROUND_SCAN: Duration = Duration::from_secs(6 * 60 * 60);
const STALE_AFTER: Duration = Duration::from_secs(10 * 60);
/// Passed when the system starts the app at login, so it stays in the tray.
const HIDDEN: &str = "--hidden";

type SharedEngine = Arc<Engine>;

fn main() {
    tauri::Builder::default()
        // Starting the app again opens the window of the one already running. That is also the way
        // in on Linux desktops that show no tray icons.
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            show_window(app)
        }))
        .plugin(tauri_plugin_autostart::Builder::new().arg(HIDDEN).build())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![
            view,
            scan,
            clear,
            running_apps,
            reveal,
            opens_at_login,
            set_opens_at_login,
            quit
        ])
        .setup(|app| {
            let home = app.path().home_dir()?;
            app.manage(SharedEngine::new(Engine::new(home, demo_sizes())));
            build_tray(app.handle())?;

            let handle = app.handle().clone();
            thread::spawn(move || {
                loop {
                    run_scan(&handle);
                    thread::sleep(BACKGROUND_SCAN);
                }
            });
            if !std::env::args().any(|argument| argument == HIDDEN) {
                show_window(app.handle());
            }
            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the window leaves the app in the tray.
            if let WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .run(tauri::generate_context!())
        .expect("CacheBroom could not start");
}

fn build_tray(app: &AppHandle) -> tauri::Result<()> {
    let menu = Menu::with_items(
        app,
        &[
            &MenuItem::with_id(app, "open", "Open CacheBroom", true, None::<&str>)?,
            &MenuItem::with_id(app, "scan", "Scan again", true, None::<&str>)?,
            &MenuItem::with_id(app, "quit", "Quit", true, None::<&str>)?,
        ],
    )?;
    let mut tray = TrayIconBuilder::with_id("main")
        .tooltip("CacheBroom")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id.as_ref() {
            "open" => show_window(app),
            "scan" => scan_in_background(app),
            "quit" => app.exit(0),
            _ => {}
        })
        // Linux trays do not report clicks, so the menu is the only way in there.
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                show_window(tray.app_handle());
            }
        });
    if let Some(icon) = app.default_window_icon() {
        tray = tray.icon(icon.clone());
    }
    tray.build(app)?;
    Ok(())
}

fn show_window(app: &AppHandle) {
    let Some(window) = app.get_webview_window("main") else {
        return;
    };
    if cfg!(windows) && !window.is_visible().unwrap_or(true) {
        place_above_tray(&window);
    }
    let _ = window.show();
    let _ = window.unminimize();
    let _ = window.set_focus();
    if app.state::<SharedEngine>().is_stale(STALE_AFTER) {
        scan_in_background(app);
    }
}

/// Bottom right of the screen, next to the Windows notification area.
fn place_above_tray(window: &WebviewWindow) {
    let (Ok(Some(monitor)), Ok(size)) = (window.primary_monitor(), window.outer_size()) else {
        return;
    };
    let area = monitor.work_area();
    let margin = (12.0 * monitor.scale_factor()) as i32;
    let x = area.position.x + area.size.width as i32 - size.width as i32 - margin;
    let y = area.position.y + area.size.height as i32 - size.height as i32 - margin;
    let _ = window.set_position(tauri::PhysicalPosition::new(x, y));
}

fn scan_in_background(app: &AppHandle) {
    let app = app.clone();
    thread::spawn(move || run_scan(&app));
}

fn run_scan(app: &AppHandle) {
    app.state::<SharedEngine>().scan(|| notify(app));
    update_tray(app);
}

/// Tells the window to fetch the latest view.
fn notify(app: &AppHandle) {
    let _ = app.emit("changed", ());
}

fn update_tray(app: &AppHandle) {
    let total = app.state::<SharedEngine>().total();
    if let Some(tray) = app.tray_by_id("main") {
        let gigabytes = total as f64 / 1e9;
        let _ = tray.set_tooltip(Some(format!("CacheBroom: {gigabytes:.1} GB in caches")));
    }
}

#[tauri::command]
fn view(engine: State<SharedEngine>) -> View {
    engine.view()
}

#[tauri::command]
fn scan(app: AppHandle) {
    scan_in_background(&app);
}

#[tauri::command]
async fn clear(app: AppHandle, ids: Vec<String>) -> Result<Outcome, String> {
    let engine = app.state::<SharedEngine>().inner().clone();
    let work = move || {
        let outcome = engine.clear(&ids, || notify(&app));
        update_tray(&app);
        outcome
    };
    tauri::async_runtime::spawn_blocking(work)
        .await
        .map_err(|error| error.to_string())
}

/// Names of open apps that own any of these items.
#[tauri::command]
async fn running_apps(
    engine: State<'_, SharedEngine>,
    ids: Vec<String>,
) -> Result<Vec<String>, ()> {
    use sysinfo::{ProcessRefreshKind, ProcessesToUpdate, System};
    let mut system = System::new();
    system.refresh_processes_specifics(ProcessesToUpdate::All, true, ProcessRefreshKind::nothing());
    let running: Vec<String> = system
        .processes()
        .values()
        .map(|process| process.name().to_string_lossy().to_lowercase())
        .collect();
    let is_running = |app: &String| running.contains(&app.to_lowercase());
    Ok(engine
        .apps(&ids)
        .into_iter()
        .filter(|(_, apps)| apps.iter().any(is_running))
        .map(|(name, _)| name)
        .collect())
}

/// Shows an item's folders in the file manager.
#[tauri::command]
fn reveal(app: AppHandle, id: String) -> Result<(), String> {
    for item in app.state::<SharedEngine>().items(&[id]) {
        for path in item.paths {
            app.opener()
                .reveal_item_in_dir(path)
                .map_err(|error| error.to_string())?;
        }
    }
    Ok(())
}

#[tauri::command]
fn opens_at_login(app: AppHandle) -> bool {
    app.autolaunch().is_enabled().unwrap_or(false)
}

#[tauri::command]
fn set_opens_at_login(app: AppHandle, enabled: bool) -> Result<(), String> {
    let autolaunch = app.autolaunch();
    let result = if enabled {
        autolaunch.enable()
    } else {
        autolaunch.disable()
    };
    result.map_err(|error| error.to_string())
}

#[tauri::command]
fn quit(app: AppHandle) {
    app.exit(0);
}

/// Debug builds can show made-up sizes for screenshots. See scripts/demo_home.py.
fn demo_sizes() -> Option<HashMap<String, u64>> {
    if !cfg!(debug_assertions) {
        return None;
    }
    let path = std::env::var_os("CACHEBROOM_DEMO_SIZES")?;
    let text = std::fs::read_to_string(path).expect("demo sizes can be read");
    Some(serde_json::from_str(&text).expect("demo sizes are valid JSON"))
}
