//! Volatile rollback of one pre-existing, managed Stage display. Never create,
//! attach or detach a monitor here. An ambiguous snapshot always expires.
use super::{rustdesk_idd, stage_rightmost};
use std::{thread, time::Duration};

type Mode = (u32, u32);
type Neighbor = (String, (i32, i32), usize, usize);

#[derive(PartialEq, Eq, Clone)]
pub(super) struct Topology {
    index: usize,
    name: String,
    origin: (i32, i32),
    others: Vec<Neighbor>,
}

impl Topology {
    pub(super) fn read(index: usize, list: &[scrap::Display]) -> Option<Self> {
        let d = list.get(index)?;
        let name = d.name();
        let origin = d.origin();
        let others: Vec<_> = list
            .iter()
            .enumerate()
            .filter(|(i, m)| *i != index && m.is_online())
            .map(|(_, m)| (m.name(), m.origin(), m.width(), m.height()))
            .collect();
        if !d.is_online()
            || name.is_empty()
            || origin.0 < 0
            || origin.1 < 0
            || others.is_empty()
            || others.iter().any(|m| m.0.is_empty() || m.0 == name)
            || !stage_rightmost(origin.0, others.iter().map(|(_, p, w, _)| (p.0, *w)))
        {
            return None;
        }
        Some(Self {
            index,
            name,
            origin,
            others,
        })
    }
}

pub(super) struct Lease {
    topology: Topology,
    initial: Mode,
    applied: Mode,
    version: u64,
}

impl Lease {
    pub(super) fn next(
        prior: Option<Self>,
        topology: Topology,
        from: Mode,
        applied: Mode,
        version: u64,
    ) -> Option<Self> {
        let initial = prior
            .filter(|p| {
                p.version.wrapping_add(1) == version && p.topology == topology && p.applied == from
            })
            .map(|p| p.initial)
            .unwrap_or(from);
        (initial != applied).then_some(Self {
            topology,
            initial,
            applied,
            version,
        })
    }

    pub(super) fn restore_version(&self, topology: &Topology, from: Mode, target: Mode) -> Option<u64> {
        (self.matches(topology, from) && self.initial == target).then_some(self.version)
    }

    fn matches(&self, topology: &Topology, actual: Mode) -> bool {
        self.topology == *topology && actual == self.applied
    }

    fn restore(&self) -> Option<bool> {
        if !super::super::super::stage_supported() {
            return None;
        }
        let available = || {
            crate::server::AUTHED_CONNS
                .try_lock()
                .is_ok_and(|v| v.is_empty())
        };
        if !available() {
            return None;
        }
        let _desktop = super::DESKTOP.try_lock().ok()?;
        let displays = scrap::Display::all().ok()?;
        let topology = Topology::read(self.topology.index, &displays)?;
        let d = displays.get(topology.index)?;
        if !self.matches(
            &topology,
            (d.width().try_into().ok()?, d.height().try_into().ok()?),
        ) {
            return None;
        }
        let mut next = 0;
        // A plug-out, manual host request or newer Stage operation revokes this
        // version under the same manager lock used for the actual mode change.
        let target = rustdesk_idd::ResizeTarget::Peer(
            &topology.name,
            &available,
            Some(self.version),
            &mut next,
        );
        rustdesk_idd::change_resolution_if_is_virtual_display(
            target,
            self.initial.0,
            self.initial.1,
        )
    }

    pub(super) fn expire_after_disconnect(self) {
        let _ = thread::Builder::new()
            .name("ruang-stage-restore".into())
            .spawn(move || {
                thread::sleep(Duration::from_secs(20));
                if self.restore() == Some(false) {
                    hbb_common::log::warn!("Ruang virtual resolution restore declined by driver");
                }
            });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ruang_stage_restore_keeps_original_across_rotation_and_cancels_on_override() {
        let t = Topology {
            index: 1,
            name: "peer".into(),
            origin: (1920, 0),
            others: vec![("main".into(), (0, 0), 1920, 1080)],
        };
        let old = (1920, 1080);
        let wide = (1816, 1252);
        let tall = (1252, 1816);
        let a = Lease::next(None, t.clone(), old, wide, 7);
        let b = Lease::next(a, t.clone(), wide, tall, 8).unwrap();
        assert_eq!(b.initial, old);
        assert!(b.matches(&t, tall));
        assert_eq!(b.restore_version(&t, tall, old), Some(8));
        assert_eq!(b.restore_version(&t, tall, wide), None);
        assert_eq!(b.restore_version(&t, wide, old), None);
        let profile = Lease::next(None, t.clone(), wide, tall, 9).unwrap();
        assert_eq!(profile.restore_version(&t, tall, wide), Some(9));
        let mut changed = t.clone();
        changed.others[0].3 = 1200;
        assert!(!b.matches(&changed, tall));
        assert!(!b.matches(&t, old));
        assert!(Lease::next(Some(b), t.clone(), tall, old, 9).is_none());
        let a = Lease::next(None, t.clone(), old, wide, 7);
        let stale = Lease::next(a, t.clone(), wide, tall, 10).unwrap();
        assert_eq!(stale.initial, wide);
        let edited = Lease::next(Some(stale), t, old, tall, 11).unwrap();
        assert_eq!(edited.initial, old);
    }
}
