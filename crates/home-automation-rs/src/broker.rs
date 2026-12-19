use rumqttd::{Broker, Config, ConnectionSettings, RouterConfig, ServerSettings};
use std::collections::HashMap;
use std::net::SocketAddr;
use std::thread;
use tracing::{error, info};

/// Start the embedded MQTT broker (rumqttd) in a background thread.
pub fn spawn_embedded(listen: &str) -> Result<(), Box<dyn std::error::Error>> {
    let listen: SocketAddr = listen.parse()?;

    let mut v4 = HashMap::new();
    v4.insert(
        "v4-1".to_string(),
        ServerSettings {
            name: "v4-1".to_string(),
            listen,
            tls: None,
            next_connection_delay_ms: 1,
            connections: ConnectionSettings {
                connection_timeout_ms: 60_000,
                max_payload_size: 1024 * 1024,
                max_inflight_count: 100,
                auth: None,
                external_auth: None,
                dynamic_filters: true,
            },
        },
    );

    let config = Config {
        id: 0,
        router: RouterConfig {
            max_connections: 100,
            max_outgoing_packet_count: 200,
            max_segment_size: 10 * 1024 * 1024,
            max_segment_count: 10,
            ..Default::default()
        },
        v4: Some(v4),
        ..Default::default()
    };

    let mut broker = Broker::new(config);
    thread::Builder::new()
        .name("rumqttd".to_string())
        .spawn(move || {
            info!(listen = %listen, "Embedded MQTT broker started");
            if let Err(e) = broker.start() {
                error!(error = %e, "Embedded MQTT broker stopped");
            }
        })?;

    Ok(())
}
