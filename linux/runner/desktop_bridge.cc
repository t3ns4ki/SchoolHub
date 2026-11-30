#include "desktop_bridge.h"
#include <libsecret/secret.h>
#include <cstring>

namespace {
constexpr char kAppId[] = "io.github.t3ns4ki.SchoolHub";

void success(FlMethodCall* call, FlValue* value = nullptr) {
  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  fl_method_call_respond(call, response, nullptr);
}
void failure(FlMethodCall* call, const char* code, const char* message) {
  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_error_response_new(code, message, nullptr));
  fl_method_call_respond(call, response, nullptr);
}
FlValue* argument(FlMethodCall* call, const char* key) {
  FlValue* args = fl_method_call_get_args(call);
  return args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, key) : nullptr;
}
const char* string_arg(FlMethodCall* call, const char* key) {
  FlValue* value = argument(call, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_STRING ? fl_value_get_string(value) : "";
}
bool bool_arg(FlMethodCall* call, const char* key) {
  FlValue* value = argument(call, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(value);
}

struct ChooserData { FlMethodCall* call; GtkFileChooserNative* chooser; };
void chosen(GtkNativeDialog*, gint result, gpointer data) {
  auto* request = static_cast<ChooserData*>(data);
  if (result == GTK_RESPONSE_ACCEPT) {
    g_autofree char* path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(request->chooser));
    g_autoptr(FlValue) value = path ? fl_value_new_string(path) : fl_value_new_null();
    success(request->call, value);
  } else { success(request->call); }
  gtk_native_dialog_destroy(GTK_NATIVE_DIALOG(request->chooser));
  g_object_unref(request->chooser);
  g_object_unref(request->call);
  delete request;
}

SecretSchema* token_schema() {
  static SecretSchema* schema = secret_schema_new(kAppId, SECRET_SCHEMA_NONE, "application", SECRET_SCHEMA_ATTRIBUTE_STRING, nullptr);
  return schema;
}
void secret_complete(GObject*, GAsyncResult* result, gpointer data) {
  auto* call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  const char* method = fl_method_call_get_name(call);
  if (std::strcmp(method, "secretRead") == 0) {
    char* token = secret_password_lookup_finish(result, &error);
    if (error) { failure(call, "NO_SECRET_BACKEND", "System secret storage is unavailable or locked"); }
    else { g_autoptr(FlValue) value = token ? fl_value_new_string(token) : fl_value_new_null(); success(call, value); }
    if (token) { secret_password_free(token); }
  } else {
    if (std::strcmp(method, "secretWrite") == 0) { secret_password_store_finish(result, &error); }
    else { secret_password_clear_finish(result, &error); }
    if (error) { failure(call, "NO_SECRET_BACKEND", "System secret storage is unavailable or locked"); }
    else { success(call); }
  }
  g_object_unref(call);
}

GVariant* setting(GDBusConnection* connection, const char* key) {
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(connection, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings", "Read", g_variant_new("(ss)", "org.freedesktop.appearance", key), G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 1500, nullptr, nullptr);
  if (!reply) { return nullptr; }
  g_autoptr(GVariant) wrapped = g_variant_get_child_value(reply, 0);
  GVariant* result = g_variant_get_variant(wrapped);
  // Some older portal implementations wrap the setting twice.
  if (g_variant_is_of_type(result, G_VARIANT_TYPE_VARIANT)) {
    GVariant* inner = g_variant_get_variant(result); g_variant_unref(result); return inner;
  }
  return result;
}
void appearance_worker(GTask* task, gpointer, gpointer, GCancellable*) {
  FlValue* value = fl_value_new_map();
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus) {
    g_autoptr(GVariant) dark = setting(bus, "color-scheme");
    if (dark && g_variant_is_of_type(dark, G_VARIANT_TYPE_UINT32)) {
      guint32 preference = g_variant_get_uint32(dark);
      if (preference != 0) { fl_value_set_string_take(value, "dark", fl_value_new_bool(preference == 1)); }
    }
    g_autoptr(GVariant) accent = setting(bus, "accent-color");
    if (accent && g_variant_is_of_type(accent, G_VARIANT_TYPE("(ddd)"))) {
      double r, g, b; g_variant_get(accent, "(ddd)", &r, &g, &b);
      if (r >= 0 && r <= 1 && g >= 0 && g <= 1 && b >= 0 && b <= 1) {
        guint32 color = 0xff000000u | (static_cast<guint32>(r * 255) << 16) | (static_cast<guint32>(g * 255) << 8) | static_cast<guint32>(b * 255);
        fl_value_set_string_take(value, "accent", fl_value_new_int(color));
      }
    }
  }
  g_task_return_pointer(task, value, reinterpret_cast<GDestroyNotify>(fl_value_unref));
}
void appearance_complete(GObject*, GAsyncResult* result, gpointer data) {
  auto* call = FL_METHOD_CALL(data);
  g_autoptr(FlValue) value = static_cast<FlValue*>(g_task_propagate_pointer(G_TASK(result), nullptr));
  success(call, value); g_object_unref(call);
}
void appearance_changed(GDBusConnection*, const gchar*, const gchar*, const gchar*, const gchar*, GVariant* parameters, gpointer data) {
  const char *ns, *key; GVariant* value;
  g_variant_get(parameters, "(&s&sv)", &ns, &key, &value);
  if (std::strcmp(ns, "org.freedesktop.appearance") == 0) { fl_method_channel_invoke_method(FL_METHOD_CHANNEL(data), "appearanceChanged", nullptr, nullptr, nullptr, nullptr); }
  g_variant_unref(value);
}

void method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* window = GTK_WINDOW(data);
  const char* name = fl_method_call_get_name(call);
  if (std::strcmp(name, "choose") == 0) {
    bool save = bool_arg(call, "save"), image = bool_arg(call, "image");
    auto* chooser = gtk_file_chooser_native_new(save ? "SchoolHub · Export" : "SchoolHub · Import", window, save ? GTK_FILE_CHOOSER_ACTION_SAVE : GTK_FILE_CHOOSER_ACTION_OPEN, nullptr, nullptr);
    gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(chooser), FALSE);
    if (save) { gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(chooser), "schoolhub-personal.json"); gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(chooser), TRUE); }
    auto* filter = gtk_file_filter_new();
    gtk_file_filter_set_name(filter, image ? "Images" : "SchoolHub JSON");
    if (image) { const char* types[] = {"image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp"}; for (const char* mime : types) gtk_file_filter_add_mime_type(filter, mime); } else { gtk_file_filter_add_pattern(filter, "*.json"); }
    gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(chooser), filter);
    auto* request = new ChooserData{FL_METHOD_CALL(g_object_ref(call)), chooser};
    g_signal_connect(chooser, "response", G_CALLBACK(chosen), request);
    gtk_native_dialog_show(GTK_NATIVE_DIALOG(chooser));
  } else if (std::strcmp(name, "iconInfo") == 0) {
    g_autoptr(FlValue) value = fl_value_new_map();
    const gchar* icon_name = gtk_window_get_default_icon_name();
    fl_value_set_string_take(value, "name", fl_value_new_string(icon_name ? icon_name : ""));
    FlValue* sizes = fl_value_new_list();
    GList* icons = gtk_window_get_icon_list(window);
    for (GList* item = icons; item; item = item->next) {
      fl_value_append_take(sizes, fl_value_new_int(gdk_pixbuf_get_width(GDK_PIXBUF(item->data))));
    }
    g_list_free(icons);
    fl_value_set_string_take(value, "sizes", sizes);
    success(call, value);
  } else if (std::strcmp(name, "appearance") == 0) {
    g_autoptr(GTask) task = g_task_new(nullptr, nullptr, appearance_complete, g_object_ref(call));
    g_task_run_in_thread(task, appearance_worker);
  } else if (std::strcmp(name, "composeEmail") == 0) {
    const char* uri = string_arg(call, "uri");
    if (!g_str_has_prefix(uri, "mailto:") || std::strlen(uri) > 24000 || !g_utf8_validate(uri, -1, nullptr)) {
      failure(call, "MAIL_URI", "Invalid mail request"); return;
    }
    for (const unsigned char* p = reinterpret_cast<const unsigned char*>(uri); *p; ++p) {
      if (*p < 32 || *p == 127) { failure(call, "MAIL_URI", "Invalid mail request"); return; }
    }
    g_autoptr(GError) error = nullptr;
    if (gtk_show_uri_on_window(window, uri, GDK_CURRENT_TIME, &error)) success(call);
    else failure(call, "MAIL_UNAVAILABLE", "No mail application is available");
  } else if (std::strcmp(name, "open") == 0) {
    const char* uri = string_arg(call, "uri");
    if (!g_str_has_prefix(uri, "https://")) { failure(call, "URI", "Only HTTPS links may be opened"); return; }
    g_autoptr(GError) error = nullptr;
    if (gtk_show_uri_on_window(window, uri, GDK_CURRENT_TIME, &error)) { success(call); }
    else { failure(call, "OPEN_URI", error->message); }
  } else if (std::strcmp(name, "clearNotifications") == 0) {
    FlValue* ids = fl_value_lookup_string(fl_method_call_get_args(call), "ids");
    if (ids && fl_value_get_type(ids) == FL_VALUE_TYPE_LIST) {
      for (size_t i = 0; i < fl_value_get_length(ids); ++i) {
        FlValue* id = fl_value_get_list_value(ids, i);
        if (fl_value_get_type(id) == FL_VALUE_TYPE_STRING) g_application_withdraw_notification(G_APPLICATION(gtk_window_get_application(window)), fl_value_get_string(id));
      }
    }
    success(call);
  } else if (std::strcmp(name, "notify") == 0) {
    g_autoptr(GNotification) notification = g_notification_new(string_arg(call, "title"));
    g_notification_set_body(notification, string_arg(call, "body"));
    g_autoptr(GIcon) icon = g_themed_icon_new(kAppId);
    g_notification_set_icon(notification, icon);
    g_application_send_notification(G_APPLICATION(gtk_window_get_application(window)), string_arg(call, "id"), notification);
    success(call);
  } else if (g_str_has_prefix(name, "secret")) {
    const char* item_id = std::strcmp(string_arg(call, "slot"), "data-key") == 0 ? "io.github.t3ns4ki.SchoolHub.data-key.v1" : kAppId;
    if (std::strcmp(name, "secretWrite") == 0) {
      const char* token = string_arg(call, "token");
      if (std::strlen(token) == 0 || std::strlen(token) > 16384) { failure(call, "TOKEN", "Invalid token"); return; }
      secret_password_store(token_schema(), SECRET_COLLECTION_DEFAULT, "SchoolHub protected local data", token, nullptr, secret_complete, g_object_ref(call), "application", item_id, nullptr);
    } else if (std::strcmp(name, "secretRead") == 0) { secret_password_lookup(token_schema(), nullptr, secret_complete, g_object_ref(call), "application", item_id, nullptr); }
    else if (std::strcmp(name, "secretClear") == 0) { secret_password_clear(token_schema(), nullptr, secret_complete, g_object_ref(call), "application", item_id, nullptr); }
    else { fl_method_call_respond_not_implemented(call, nullptr); }
  } else { fl_method_call_respond_not_implemented(call, nullptr); }
}
}  // namespace

void schoolhub_desktop_bridge(FlView* view, GtkWindow* window) {
  if (g_file_test("/.flatpak-info", G_FILE_TEST_EXISTS)) {
    g_setenv("GTK_USE_PORTAL", "1", TRUE);
    g_setenv("GIO_USE_PORTALS", "1", TRUE);
    // Let libsecret select a supported Secret portal/file or Secret Service
    // backend. "portal" is not a libsecret backend extension name.
    // Reference: GNOME/libsecret secret-backend.c backend_get_impl_type().
  }
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)), "io.github.t3ns4ki.SchoolHub/desktop", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method, window, nullptr);
  g_object_set_data_full(G_OBJECT(view), "schoolhub-channel", channel, g_object_unref);
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus) {
    guint id = g_dbus_connection_signal_subscribe(bus, "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Settings", "SettingChanged", "/org/freedesktop/portal/desktop", nullptr, G_DBUS_SIGNAL_FLAGS_NONE, appearance_changed, g_object_ref(channel), g_object_unref);
    // The process terminates when its last window closes; there is no daemon.
    g_object_set_data(G_OBJECT(view), "schoolhub-settings-subscription", GUINT_TO_POINTER(id));
  }
}
