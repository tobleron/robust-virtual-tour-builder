// @efficiency-role: ignored
use super::graph::{Hotspot, Scene};

use super::utils;
use std::collections::HashSet;

fn create_scene(name: &str, auto_forward: bool, targets: Vec<(&str, bool)>) -> Scene {
    Scene {
        id: name.to_string(),
        name: name.to_string(),
        is_auto_forward: auto_forward,
        hotspots: targets
            .into_iter()
            .map(|(t, is_return)| Hotspot {
                link_id: None,
                yaw: 0.0,
                pitch: 0.0,
                target: t.to_string(),
                target_yaw: None,
                target_pitch: None,
                is_return_link: Some(is_return),
                view_frame: None,
            })
            .collect(),
    }
}

#[test]
fn test_auto_forward_chain() -> Result<(), Box<dyn std::error::Error>> {
    let scenes = vec![
        create_scene("A", false, vec![("B", false)]),
        create_scene("B", true, vec![("C", false)]),
        create_scene("C", true, vec![("D", false)]),
        create_scene("D", false, vec![]),
    ];

    let mut visited = HashSet::new();
    // Start at B
    let start_idx = 1;
    let result_idx = utils::follow_auto_forward_chain(&scenes, start_idx, &mut visited, false)?;
    assert_eq!(scenes[result_idx].name, "D");
    Ok(())
}

#[test]
fn test_auto_forward_loop() -> Result<(), Box<dyn std::error::Error>> {
    let scenes = vec![
        create_scene("A", true, vec![("B", false)]),
        create_scene("B", true, vec![("A", false)]),
    ];

    let mut visited = HashSet::new();
    let result_idx = utils::follow_auto_forward_chain(&scenes, 0, &mut visited, false)?;
    // Loop detected: 0 visited->jump to 1. 1 visited->jump to 0. 0 visited. stop.
    assert_eq!(scenes[result_idx].name, "B");
    Ok(())
}

#[test]
fn test_broken_link_stops_chain() -> Result<(), Box<dyn std::error::Error>> {
    let scenes = vec![create_scene("A", true, vec![("B", false)])];

    let mut visited = HashSet::new();
    let result_idx = utils::follow_auto_forward_chain(&scenes, 0, &mut visited, false)?;
    // Should stop at A (0) because B is missing
    assert_eq!(result_idx, 0);
    Ok(())
}

// The authored route the user asked for on Dec 16: corridor, kitchen, back
// through the same corridor, then the living room. The walk used to stop at the
// kitchen, because the corridor was already in its visited-scene set, and the
// export then rendered two scenes. Tracking taken links instead of seen scenes
// keeps the authored route followable.
#[test]
fn test_walk_follows_authored_route_through_a_revisit() -> Result<(), Box<dyn std::error::Error>> {
    let scenes = vec![
        create_scene(
            "corridor",
            false,
            vec![("kitchen", false), ("living", false)],
        ),
        create_scene("kitchen", false, vec![("corridor", false)]),
        create_scene("living", false, vec![]),
    ];

    let path = super::walk::calculate_walk_path(scenes, false)?;
    let idx: Vec<usize> = path.iter().map(|step| step.idx).collect();
    assert_eq!(
        idx,
        vec![0, 1, 0, 2],
        "walk should revisit the corridor and then branch to the living room"
    );
    Ok(())
}

// The other half of that change: following links must still terminate. Two
// scenes pointing at each other reuse the same two links, so the walk stops
// after coming back rather than ping-ponging until the step cap.
#[test]
fn test_walk_terminates_on_two_scene_ping_pong() -> Result<(), Box<dyn std::error::Error>> {
    let scenes = vec![
        create_scene("a", false, vec![("b", false)]),
        create_scene("b", false, vec![("a", false)]),
    ];

    let path = super::walk::calculate_walk_path(scenes, false)?;
    let idx: Vec<usize> = path.iter().map(|step| step.idx).collect();
    assert_eq!(idx, vec![0, 1, 0]);
    Ok(())
}
