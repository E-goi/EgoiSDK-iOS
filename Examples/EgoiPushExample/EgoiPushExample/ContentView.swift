import CoreLocation
import EgoiPushKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: ExampleModel
    @State private var field = "email"
    @State private var value = ""
    @State private var locationStatus = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Permissions") {
                    Button("Allow notifications") {
                        Task {
                            do {
                                let granted = try await EgoiPush.shared.requestNotificationAuthorization()
                                model.log("Notifications \(granted ? "allowed" : "denied")")
                            } catch {
                                model.log("Permission error: \(error.localizedDescription)")
                            }
                        }
                    }
                    Button("Allow location while in use") {
                        Task { updateLocation(await EgoiPush.shared.location.requestWhenInUseAuthorization()) }
                    }
                    Button("Allow location always (geopush in background)") {
                        Task { updateLocation(await EgoiPush.shared.location.requestAlwaysAuthorization()) }
                    }
                    if !locationStatus.isEmpty {
                        LabeledContent("Location", value: locationStatus)
                    }
                }

                Section {
                    TextField("Field", text: $field)
                        .textInputAutocapitalization(.never)
                    TextField("Value", text: $value)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    Button("Link this device") {
                        Task {
                            do {
                                try await EgoiPush.shared.identify(field: field, value: value)
                                model.log("Device linked to \(field)")
                            } catch {
                                model.log("Link failed: \(error.localizedDescription)")
                            }
                        }
                    }
                    .disabled(value.isEmpty)
                } header: {
                    Text("Contact")
                } footer: {
                    Text("Links the device to the contact whose list field matches this value.")
                }

                Section("Dialog") {
                    Toggle("Use my own dialog", isOn: $model.useCustomDialog)
                    if let url = model.lastDeepLink {
                        LabeledContent("Last deep link", value: url.absoluteString)
                    }
                }

                Section {
                    Button("Simulate a geopush") {
                        Task { await model.simulateGeoPush() }
                    }
                    Button("Register action buttons (simulator)") {
                        Task { await model.registerSimulatedButtons() }
                    }
                } header: {
                    Text("Debug")
                } footer: {
                    Text("Hands the SDK the payload a silent geopush carries (200 m around Porto). On the simulator, then run: xcrun simctl location booted set 41.1579,-8.6291")
                }

                Section("Log") {
                    if model.entries.isEmpty {
                        Text("Nothing yet").foregroundStyle(.secondary)
                    }
                    ForEach(model.entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.text).font(.callout)
                            Text(entry.date, style: .time).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("E-goi Push")
            .alert(
                model.pendingDialog?.title ?? "",
                isPresented: Binding(
                    get: { model.pendingDialog != nil },
                    set: { if !$0 { model.pendingDialog = nil } }
                ),
                presenting: model.pendingDialog
            ) { message in
                Button(message.action?.cancelTitle ?? "Close", role: .cancel) {
                    Task { await EgoiPush.shared.dismissAction(for: message) }
                }
                Button(message.action?.title ?? "Open") {
                    Task { await EgoiPush.shared.performAction(for: message) }
                }
            } message: { message in
                Text(message.body)
            }
        }
    }

    private func updateLocation(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedAlways: locationStatus = "Always"
        case .authorizedWhenInUse: locationStatus = "While in use"
        case .denied: locationStatus = "Denied"
        case .restricted: locationStatus = "Restricted"
        default: locationStatus = "Not decided"
        }
        model.log("Location: \(locationStatus)")
    }
}
