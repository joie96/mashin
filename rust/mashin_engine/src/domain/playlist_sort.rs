//! Plans a playlist permutation using stable block moves, not track identities.

use super::media::Track;
use rand::seq::SliceRandom;
use serde::Deserialize;

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum PlaylistSortField {
    Title,
    Artist,
    Album,
    Year,
    Duration,
    Random,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct PlaylistSort {
    pub(crate) field: PlaylistSortField,
    pub(crate) is_descending: bool,
}

pub(crate) struct PlaylistBlockMove {
    pub(crate) positions: Vec<u32>,
    pub(crate) uris: Vec<String>,
}

pub(crate) struct PlaylistSortPlan {
    pub(crate) moves: Vec<PlaylistBlockMove>,
    pub(crate) expected_uris: Vec<String>,
}

impl PlaylistSort {
    pub(crate) fn plan(&self, tracks: &[Track]) -> Result<PlaylistSortPlan, String> {
        let mut tracks = tracks.iter().collect::<Vec<_>>();
        tracks.sort_by_key(|track| track.media.position);
        let uris = tracks
            .iter()
            .enumerate()
            .map(|(index, track)| {
                let uri = track.media.uri.as_ref().map(|uri| uri.as_str());
                match (track.media.position, uri) {
                    (Some(position), Some(uri))
                        if position as usize == index + 1 && !uri.trim().is_empty() =>
                    {
                        Ok(uri)
                    }
                    _ => Err("playlist contains entries with missing positions or URIs".to_owned()),
                }
            })
            .collect::<Result<Vec<_>, _>>()?;
        let mut target = (0..tracks.len()).collect::<Vec<_>>();
        match self.field {
            PlaylistSortField::Title => {
                self.sort_by(&mut target, |index| text_key(&tracks[index].media.name))
            }
            PlaylistSortField::Artist => self.sort_by(&mut target, |index| {
                tracks[index]
                    .artists
                    .first()
                    .and_then(|artist| text_key(&artist.media.name))
            }),
            PlaylistSortField::Album => self.sort_by(&mut target, |index| {
                tracks[index]
                    .album
                    .as_ref()
                    .and_then(|album| text_key(&album.media.name))
            }),
            PlaylistSortField::Year => self.sort_by(&mut target, |index| {
                tracks[index]
                    .album
                    .as_ref()
                    .and_then(|album| album.year)
                    .filter(|year| *year > 0)
            }),
            PlaylistSortField::Duration => self.sort_by(&mut target, |index| {
                let duration = tracks[index].duration;
                (duration > 0).then_some(duration)
            }),
            PlaylistSortField::Random if target.len() > 1 => {
                target.shuffle(&mut rand::rng());
                if target.iter().copied().eq(0..target.len()) {
                    target.swap(0, 1);
                }
            }
            PlaylistSortField::Random => {}
        }
        Ok(PlaylistSortPlan {
            moves: plan_block_moves(&target, &uris),
            expected_uris: target
                .into_iter()
                .map(|index| uris[index].to_owned())
                .collect(),
        })
    }

    // Missing metadata always sorts last; ties preserve the existing playlist order.
    fn sort_by<Key: Ord>(&self, target: &mut [usize], key: impl Fn(usize) -> Option<Key>) {
        if self.is_descending {
            target.sort_by_cached_key(|&index| {
                let key = key(index);
                (key.is_none(), std::cmp::Reverse(key))
            });
        } else {
            target.sort_by_cached_key(|&index| {
                let key = key(index);
                (key.is_none(), key)
            });
        }
    }
}

fn text_key(value: &str) -> Option<String> {
    let value = value.trim();
    (!value.is_empty()).then(|| value.to_lowercase())
}

// Stable radix passes need at most ceil(log2(n)) requests, even for a reversed playlist.
fn plan_block_moves(target: &[usize], uris: &[&str]) -> Vec<PlaylistBlockMove> {
    let mut order = (0..target.len()).collect::<Vec<_>>();
    let mut rank = vec![0; target.len()];
    for (target_index, &source_index) in target.iter().enumerate() {
        rank[source_index] = target_index;
    }
    let mut moves = Vec::new();
    let mut bit = 1;
    while bit < order.len() && order != target {
        let mut positions = Vec::new();
        let mut selected = Vec::new();
        let mut remaining = Vec::new();
        for (index, &source) in order.iter().enumerate() {
            if rank[source] & bit == 0 {
                positions.push(index as u32 + 1);
                selected.push(source);
            } else {
                remaining.push(source);
            }
        }
        if !positions.iter().copied().eq(1..=positions.len() as u32) {
            moves.push(PlaylistBlockMove {
                positions,
                uris: selected
                    .iter()
                    .map(|&source| uris[source].to_owned())
                    .collect(),
            });
            selected.extend(remaining);
            order = selected;
        }
        bit <<= 1;
    }
    moves
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn block_moves_reproduce_each_permutation_with_occurrence_guards() {
        fn verify(target: &mut [usize], index: usize, uris: &[&str]) {
            if index == target.len() {
                let mut playlist = (0..target.len()).collect::<Vec<_>>();
                let moves = plan_block_moves(target, uris);
                assert!(moves.len() <= 3);
                for step in moves {
                    let mut block = Vec::new();
                    for (&position, uri) in step.positions.iter().zip(&step.uris) {
                        let occurrence = playlist[position as usize - 1];
                        assert_eq!(uris[occurrence], uri);
                        block.push(occurrence);
                    }
                    for position in step.positions.into_iter().rev() {
                        playlist.remove(position as usize - 1);
                    }
                    block.extend(playlist);
                    playlist = block;
                }
                assert_eq!(playlist, target);
                return;
            }
            for next in index..target.len() {
                target.swap(index, next);
                verify(target, index + 1, uris);
                target.swap(index, next);
            }
        }
        verify(&mut [0, 1, 2, 3, 4, 5], 0, &["a", "b", "b", "d", "e", "f"]);
    }

    #[test]
    fn metadata_sort_is_stable_and_keeps_unknown_values_last() {
        let mut tracks = [
            ("alpha", 1, Some(2024)),
            ("missing", 2, None),
            ("bravo", 3, Some(2001)),
            ("charlie", 4, Some(2024)),
        ]
        .map(|(id, position, year)| {
            serde_json::from_value(json!({
                "item_id": id, "provider": "test", "name": id, "position": position, "uri": id,
                "album": {"item_id": id, "provider": "test", "name": id, "year": year}
            }))
            .unwrap()
        });
        for (is_descending, expected) in [
            (false, ["bravo", "alpha", "charlie", "missing"]),
            (true, ["alpha", "charlie", "bravo", "missing"]),
        ] {
            let sort = PlaylistSort {
                field: PlaylistSortField::Year,
                is_descending,
            };
            assert_eq!(sort.plan(&tracks).unwrap().expected_uris, expected);
        }
        tracks[0].media.position = Some(5);
        let sort = PlaylistSort {
            field: PlaylistSortField::Title,
            is_descending: false,
        };
        assert!(sort.plan(&tracks).is_err());
    }
}
