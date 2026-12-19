//! Minimal MQTT helper for local smoke tests.
//! Usage:
//!   cargo run -p home-automation-rs --example mqtt_smoke -- pub <topic> <payload>
//!   cargo run -p home-automation-rs --example mqtt_smoke -- sub <topic> <timeout_secs>

use rumqttc::{AsyncClient, Event, MqttOptions, Packet, QoS};
use std::time::Duration;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).map(String::as_str).unwrap_or("");
    let topic = args.get(2).ok_or("missing topic")?.clone();
    let value = args.get(3).ok_or("missing payload/timeout")?.clone();

    let broker = std::env::var("MQTT_BROKER").unwrap_or_else(|_| "127.0.0.1".to_string());
    let port: u16 = std::env::var("MQTT_PORT")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(1883);

    let mut opts = MqttOptions::new(format!("mqtt-smoke-{mode}"), broker, port);
    opts.set_keep_alive(Duration::from_secs(30));
    let (client, mut eventloop) = AsyncClient::new(opts, 16);

    match mode {
        "pub" => {
            client.publish(&topic, QoS::AtLeastOnce, false, value).await?;
            // Wait for the publish to leave the client.
            loop {
                match eventloop.poll().await? {
                    Event::Outgoing(rumqttc::Outgoing::Publish(_)) => break,
                    _ => {}
                }
            }
            println!("published {topic}");
        }
        "sub" => {
            let timeout: u64 = value.parse()?;
            client.subscribe(&topic, QoS::AtLeastOnce).await?;
            let deadline = tokio::time::Instant::now() + Duration::from_secs(timeout);
            loop {
                let next = tokio::time::timeout_at(deadline, eventloop.poll()).await;
                match next {
                    Ok(Ok(Event::Incoming(Packet::Publish(p)))) => {
                        println!("{} {}", p.topic, String::from_utf8_lossy(&p.payload));
                        break;
                    }
                    Ok(Ok(_)) => {}
                    Ok(Err(e)) => return Err(e.into()),
                    Err(_) => {
                        eprintln!("timeout waiting for {topic}");
                        std::process::exit(2);
                    }
                }
            }
        }
        _ => return Err("usage: pub <topic> <payload> | sub <topic> <timeout_secs>".into()),
    }
    Ok(())
}
