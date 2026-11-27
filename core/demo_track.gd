class_name DemoTrack
extends RefCounted
## Small closed test circuit (about 900 m) that contains every track feature once.
## Used by the core tests, the placeholder viewer, and by other modules until the
## real level exists.
##
## Marks, in lap order:
##   start       straight with rails, s = 0
##   loop        vertical loop, radius 18 m, exit 22 m to the right of the entry
##   corkscrew   360 deg barrel roll (roll right) on a straight
##   ramp        short climb into the jump
##   gap         12 m jump gap on a crest (clearable at top speed, not at low speed)
##   landing     road resumes
##   wrap        convex wrap: 180 deg of negative pitch over and under
##   inverted    upside-down stretch below the upper deck (up = world down)
##   untwist     180 deg roll back upright
##   norail      narrow stretch (half-width 5 m) with no rails
##   turn_right  banked right turn
##   climb       banked left helix climbing 40 m back to the start level
##   home        flat straight into the closing connector

const LOOP_RADIUS := 18.0
const WRAP_RADIUS := 20.0
const GAP_LENGTH := 12.0
const NARROW_HALF_WIDTH := 5.0


static func build() -> TrackPath:
	var b := TrackBuilder.new(Transform3D.IDENTITY, 1.0, 8.0)
	b.straight(20.0)
	b.mark("start")
	b.straight(30.0)
	b.mark("loop")
	b.loop(LOOP_RADIUS, 22.0)
	b.straight(12.0)
	b.mark("corkscrew")
	b.twist(360.0, 96.0)
	b.straight(12.0)
	b.mark("ramp")
	var gap_deg := rad_to_deg(GAP_LENGTH / 40.0)
	b.pitch(13.0, 60.0)
	b.pitch(-4.4, 40.0)
	b.mark("gap")
	b.surface(false)
	b.pitch(-gap_deg, 40.0)
	b.surface(true)
	b.mark("landing")
	b.pitch(-4.4, 40.0)
	b.pitch(gap_deg + 8.8 - 13.0, 60.0)
	b.straight(16.0)
	b.mark("wrap")
	b.pitch(-180.0, WRAP_RADIUS)
	b.mark("inverted")
	b.straight(50.0)
	b.mark("untwist")
	b.twist(180.0, 56.0)
	b.straight(10.0)
	b.mark("norail")
	b.walls(false, false)
	b.width(NARROW_HALF_WIDTH, 16.0)
	b.straight(70.0)
	b.width(8.0, 16.0)
	b.walls(true, true)
	b.straight(35.0)
	b.mark("turn_right")
	b.turn(-90.0, 30.0, 22.0)
	b.straight(22.0)
	b.mark("climb")
	b.bank(-18.0)
	b.segment(deg_to_rad(270.0) * 30.0, 270.0, 0.0, 0.0, 0.0, 40.32)
	b.bank(0.0)
	b.mark("home")
	b.straight(10.0)
	return b.build(true)
