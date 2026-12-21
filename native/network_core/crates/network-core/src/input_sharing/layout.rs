type Point = (i32, i32);
const ENTRY_INSET: i32 = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(i32)]
pub enum Edge {
    Left,
    Right,
    Top,
    Bottom,
}

impl TryFrom<i32> for Edge {
    type Error = ();
    fn try_from(value: i32) -> Result<Self, Self::Error> {
        match value {
            0 => Ok(Self::Left),
            1 => Ok(Self::Right),
            2 => Ok(Self::Top),
            3 => Ok(Self::Bottom),
            _ => Err(()),
        }
    }
}

impl Edge {
    pub fn opposite(self) -> Self {
        match self {
            Self::Left => Self::Right,
            Self::Right => Self::Left,
            Self::Top => Self::Bottom,
            Self::Bottom => Self::Top,
        }
    }

    fn outward(self, (dx, dy): Point) -> i32 {
        match self {
            Self::Left => dx.saturating_neg(),
            Self::Right => dx,
            Self::Top => dy.saturating_neg(),
            Self::Bottom => dy,
        }
    }

    /// Entry is three pixels inside the edge. Require an outward stroke
    /// past that inset, in one sample or several, without a time lockout.
    pub(super) fn reverse_intent(self, delta: Point, distance: &mut i32) -> bool {
        let normal = self.outward(delta);
        let tangent = if self.vertical() { delta.1 } else { delta.0 };
        if normal <= tangent.saturating_abs() {
            *distance = 0;
            return false;
        }
        *distance = distance.saturating_add(normal);
        *distance > ENTRY_INSET
    }

    fn vertical(self) -> bool {
        matches!(self, Self::Left | Self::Right)
    }
}

#[derive(Clone, Copy)]
pub struct Rect {
    x: i32,
    y: i32,
    right: i32,
    bottom: i32,
}

impl Rect {
    pub fn new(x: i32, y: i32, width: i32, height: i32) -> Option<Self> {
        if !(-100_000..=100_000).contains(&x)
            || !(-100_000..=100_000).contains(&y)
            || !(24..=32_768).contains(&width)
            || !(24..=32_768).contains(&height)
        {
            return None;
        }
        Some(Self {
            x,
            y,
            right: x + width - 1,
            bottom: y + height - 1,
        })
    }

    fn contains(self, (x, y): Point) -> bool {
        (self.x..=self.right).contains(&x) && (self.y..=self.bottom).contains(&y)
    }

    fn span(self, edge: Edge) -> (i32, i32) {
        if edge.vertical() {
            (self.y, self.bottom)
        } else {
            (self.x, self.right)
        }
    }

    fn boundary(self, edge: Edge, along: i32, inset: i32) -> Point {
        match edge {
            Edge::Left => (self.x + inset, along),
            Edge::Right => (self.right - inset, along),
            Edge::Top => (along, self.y + inset),
            Edge::Bottom => (along, self.bottom - inset),
        }
    }

    fn clamp(self, (x, y): Point) -> Point {
        (x.clamp(self.x, self.right), y.clamp(self.y, self.bottom))
    }
}

/// Coordinates are in the platform's desktop space, with a top-left origin
/// for each rectangle. Another local display takes priority over an edge link.
pub struct Layout {
    displays: Vec<Rect>,
    selected: usize,
    pub edge: Edge,
    start: u16,
    end: u16,
}

impl Layout {
    pub fn new(
        displays: Vec<Rect>,
        selected: usize,
        edge: Edge,
        start: u16,
        end: u16,
    ) -> Option<Self> {
        (displays.len() <= 16 && selected < displays.len() && start < end).then_some(Self {
            displays,
            selected,
            edge,
            start,
            end,
        })
    }

    fn usable(&self, edge: Edge, along: i32) -> bool {
        let rect = self.displays[self.selected];
        let (start, end) = rect.span(edge);
        let outside = rect.boundary(edge, along, -1);
        along >= start + 10
            && along <= end - 10
            && self
                .displays
                .iter()
                .enumerate()
                .all(|(i, other)| i == self.selected || !other.contains(outside))
    }

    pub fn crossing(&self, edge: Edge, point: Point, delta: Point) -> Option<u16> {
        let rect = self.displays[self.selected];
        let (start, end) = rect.span(edge);
        let (x, y) = point;
        let along = if edge.vertical() { y } else { x };
        if edge.outward(delta) <= 0 || !self.usable(edge, along) {
            return None;
        }
        // Allow 1px tolerance at the outer boundary (including exclusive
        // width/height coordinates on fractional Retina displays where
        // CGEvent.location can report x == width or truncate 1px inside).
        let on_edge = match edge {
            Edge::Left => (rect.x - 1..=rect.x + 1).contains(&x),
            Edge::Right => (rect.right - 1..=rect.right + 1).contains(&x),
            Edge::Top => (rect.y - 1..=rect.y + 1).contains(&y),
            Edge::Bottom => (rect.bottom - 1..=rect.bottom + 1).contains(&y),
        };
        if !on_edge {
            return None;
        }
        let clamped = along.clamp(start, end);
        let fraction = ((clamped - start) * i32::from(u16::MAX) / (end - start)) as u16;
        (self.start..=self.end).contains(&fraction).then_some(
            ((u32::from(fraction.saturating_sub(self.start)) * u32::from(u16::MAX))
                / u32::from(self.end - self.start)) as u16,
        )
    }

    pub fn entry(&self, edge: Edge, fraction: u16) -> Option<Point> {
        let rect = self.displays[self.selected];
        let (lo, hi) = rect.span(edge);
        let ratio = u32::from(self.start)
            + u32::from(fraction) * u32::from(self.end - self.start) / u32::from(u16::MAX);
        let preferred =
            (lo + ((hi - lo) as u32 * ratio / u32::from(u16::MAX)) as i32).clamp(lo + 10, hi - 10);
        // Rounding or different local monitor spacing can put the mapped point
        // on a locally connected edge. Use the nearest exposed point.
        (lo + 10..=hi - 10)
            .filter(|&along| self.usable(edge, along))
            .min_by_key(|&along| along.abs_diff(preferred))
            .map(|along| rect.boundary(edge, along, ENTRY_INSET))
    }

    /// Always enters proportionally on the user-selected display (`self.selected`)
    /// 3px inside `edge`, never snapping away to a partial-overhang corner when
    /// another local or virtual monitor borders part of `edge`.
    pub fn entry_or_fallback(&self, edge: Edge, fraction: u16) -> Point {
        let rect = self.displays[self.selected];
        let (lo, hi) = rect.span(edge);
        let ratio = u32::from(self.start)
            + u32::from(fraction) * u32::from(self.end - self.start) / u32::from(u16::MAX);
        let preferred =
            (lo + ((hi - lo) as u32 * ratio / u32::from(u16::MAX)) as i32).clamp(lo + 10, hi - 10);
        rect.boundary(edge, preferred, ENTRY_INSET)
    }

    /// A coalesced swipe may overshoot the edge in one sample. Check the
    /// clamped destination too, but keep tangential movement on this screen.
    pub(super) fn return_crossing(&self, edge: Edge, point: Point, delta: Point) -> Option<u16> {
        if let Some(hit) = self.crossing(edge, point, delta) {
            return Some(hit);
        }
        let rect = self.displays[self.selected];
        let normal = edge.outward(delta);
        let tangent = if edge.vertical() { delta.1 } else { delta.0 };
        if !rect.contains(point) || normal <= tangent.abs() {
            return None;
        }
        let next = self.move_pointer(point, delta);
        if next == (point.0 + delta.0, point.1 + delta.1) {
            return None;
        }
        self.crossing(edge, next, delta)
    }

    pub fn move_pointer(&self, point: Point, (dx, dy): Point) -> Point {
        let next = (point.0.saturating_add(dx), point.1.saturating_add(dy));
        if self.displays.iter().any(|rect| rect.contains(next)) {
            return next;
        }
        self.displays
            .iter()
            .find(|rect| rect.contains(point))
            .unwrap_or(&self.displays[self.selected])
            .clamp(next)
    }

    pub(crate) fn center(&self) -> Point {
        let rect = self.displays[self.selected];
        ((rect.x + rect.right) / 2, (rect.y + rect.bottom) / 2)
    }
}
