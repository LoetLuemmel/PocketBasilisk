//
//  GestureInputView.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-07-26.
//

import UIKit

class GestureInputView: UIView {
	enum DraggingMode {
		case none
		case twoFingers
		case threeFingers
	}

	enum TwoFingerGestureFingerRelease {
		case firstFinger
		case secondFinger
		case both
	}

	private var touchDictionary = [UITouch: CGPoint]()
	private var draggingMode: DraggingMode = .none
	private var secondFingerTouch: UITouch?
	private var state: OverlayState

	var isDragging: Bool {
		draggingMode != .none
	}

	var reportTwoFingerDragProgress: ((CGFloat) -> Void)?
	var reportThreeFingerDragProgress: ((CGVector) -> Void)?
	var reportSecondFingerDragProgress: ((CGVector) -> Void)?
	var didBeginThreeFingerGesture: (() -> Void)?
	var didReleaseThreeFingerGesture: (() -> Void)?
	var didBeginTwoFingerGesture: (() -> Void)?
	var didReleaseTwoFingerGesture: (() -> Void)?
	var didReleaseOneFingerDuringTwoFingerGesture: ((TwoFingerGestureFingerRelease) -> Void)?

	init(state: OverlayState) {
		self.state = state

		super.init(frame: .zero)

		isMultipleTouchEnabled = true
		backgroundColor = .darkGray.withAlphaComponent(0)

	}

#if targetEnvironment(macCatalyst)
	// Catalyst: SDL's window transposes on refocus and clamps mouse-x, so the
	// guest cursor follows the UIKit pointer instead. Buttons still go through
	// SDL. Hover covers button-up moves; touchesMoved covers drags.
	private weak var catalystHover: UIHoverGestureRecognizer?

	override func didMoveToWindow() {
		super.didMoveToWindow()
		// Attach to the window, not this view: SDL's transposed view geometry
		// can shrink this view and clip the pointer at the wrong edge.
		if let window, catalystHover == nil {
			let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleCatalystPointerHover(_:)))
			window.addGestureRecognizer(hover)
			catalystHover = hover
		}
		if let window {
			installCatalystScrollRecognizer(on: window)
		}
	}

	@objc private func handleCatalystPointerHover(_ recognizer: UIHoverGestureRecognizer) {
		guard state != .editingGamepad, let window else { return }
		let p = recognizer.location(in: window)
		objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
	}

	// Catalyst: SDL takes wheel input from GCMouse, which gets no scroll events
	// here. A pan recognizer that accepts only scroll input (no touch types)
	// sees mouse wheel and trackpad scrolling without taking clicks or drags.
	private weak var catalystScroll: UIPanGestureRecognizer?
	private var catalystScrollRemainder: CGFloat = 0
	// Points of scroll per wheel step.
	private static let catalystScrollStep: CGFloat = 12

	private func installCatalystScrollRecognizer(on window: UIWindow) {
		guard catalystScroll == nil else { return }
		let scroll = UIPanGestureRecognizer(target: self, action: #selector(handleCatalystScroll(_:)))
		scroll.allowedScrollTypesMask = .all
		scroll.allowedTouchTypes = []
		scroll.cancelsTouchesInView = false
		window.addGestureRecognizer(scroll)
		catalystScroll = scroll
	}

	@objc private func handleCatalystScroll(_ recognizer: UIPanGestureRecognizer) {
		switch recognizer.state {
		case .began:
			catalystScrollRemainder = 0
		case .changed:
			break
		default:
			catalystScrollRemainder = 0
			return
		}
		guard state != .editingGamepad else { return }
		// Translation follows the content, already adjusted for the user's
		// natural scrolling setting: positive y shows content above, which is
		// a wheel-up step.
		let dy = recognizer.translation(in: recognizer.view).y
		recognizer.setTranslation(.zero, in: recognizer.view)
		catalystScrollRemainder += dy
		let steps = Int(catalystScrollRemainder / Self.catalystScrollStep)
		guard steps != 0 else { return }
		catalystScrollRemainder -= CGFloat(steps) * Self.catalystScrollStep
		objc_ADBMouseWheelSteps(steps)
	}
#endif
	
	required init?(coder: NSCoder) { fatalError() }

	/// While the handwriting strip is open the hand rests on the screen: finger and palm
	/// touches are then ignored, and only the Apple Pencil moves and clicks the mouse.
	var ignoresDirectTouches = false

	private func palmFiltered(_ touches: Set<UITouch>) -> Set<UITouch> {
		guard ignoresDirectTouches else { return touches }
		return touches.filter { $0.type != .direct }
	}

	// MARK: Holding back a landing finger
	//
	// A three-finger swipe (keyboard, gamepad) starts with one finger, and its landing used
	// to reach the Mac at once as a click at that spot: the swipe that opens the keyboard
	// first clicked the desktop and took the focus from the window one wanted to type into.
	// So a finger landing on an empty screen is held back for a moment. If three fingers
	// are down by then, it is a gesture and the Mac sees none of its touches; otherwise the
	// held landings go on (in order), late by at most `landingHoldTime`. A finger that lifts
	// or moves off its spot ends the wait early, so taps and drags work as before. The
	// Apple Pencil is never held back.

	// Held landings are handed straight to SDL's view, not up the responder chain: UIKit
	// drops a touch forwarded up the chain outside its own delivery (from a timer, or after
	// the finger lifted), and one-finger taps then never reached the Mac (as with the pinch
	// zoom, 2026-12-19). A quick tap's release follows its press by `tapReleaseDelay`: both
	// at once would reach the Mac within one poll of the mouse, and the click would be lost.

	/// SDL's view (set by OverlayViewController); touches go to it directly.
	weak var sdlCoordinateView: UIView?

	private static let landingHoldTime: TimeInterval = 0.12
	private static let tapReleaseDelay: TimeInterval = 0.05
	private static let landingHoldSlop: CGFloat = 10
	private var heldLandings: [(touches: Set<UITouch>, event: UIEvent?)] = []
	private var heldStart = [UITouch: CGPoint]()
	private var landingHold: DispatchWorkItem?
	private var gestureSuppressed = false	// three fingers landed while held: forward nothing

	private func forwardBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		if gestureSuppressed {
			return
		}
		if landingHold != nil {
			if touchDictionary.count >= 3 {
				landingHold?.cancel()
				landingHold = nil
				heldLandings = []
				heldStart = [:]
				gestureSuppressed = true
			} else {
				holdLanding(touches, with: event)
			}
			return
		}
		if touchDictionary.count == touches.count, touches.allSatisfy({ $0.type == .direct }) {
			holdLanding(touches, with: event)
			let release = DispatchWorkItem { [weak self] in self?.releaseHeldLandings() }
			landingHold = release
			DispatchQueue.main.asyncAfter(deadline: .now() + Self.landingHoldTime, execute: release)
			return
		}
		sendBegan(touches, with: event)
	}

	private func sendBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		if let sdlView = sdlCoordinateView { sdlView.touchesBegan(touches, with: event) } else { super.touchesBegan(touches, with: event) }
	}

	private func sendMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		if let sdlView = sdlCoordinateView { sdlView.touchesMoved(touches, with: event) } else { super.touchesMoved(touches, with: event) }
	}

	private func sendEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		if let sdlView = sdlCoordinateView { sdlView.touchesEnded(touches, with: event) } else { super.touchesEnded(touches, with: event) }
	}

	private func sendCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		if let sdlView = sdlCoordinateView { sdlView.touchesCancelled(touches, with: event) } else { super.touchesCancelled(touches, with: event) }
	}

	private func holdLanding(_ touches: Set<UITouch>, with event: UIEvent?) {
		heldLandings.append((touches, event))
		for touch in touches {
			heldStart[touch] = touch.location(in: self)
		}
	}

	private func releaseHeldLandings() {
		landingHold?.cancel()
		landingHold = nil
		let landings = heldLandings
		heldLandings = []
		heldStart = [:]
		for landing in landings {
			sendBegan(landing.touches, with: landing.event)
		}
	}

	/// For moved/ended/cancelled touches: whether they go on to the Mac.
	/// Returns false when nothing (more) goes to the Mac for these touches.
	private func forwardsFollowUp(_ touches: Set<UITouch>, ends: Bool, with event: UIEvent? = nil) -> Bool {
		if gestureSuppressed {
			return false
		}
		if landingHold != nil && ends {
			// A quick tap, still held: press now, release a moment later
			releaseHeldLandings()
			DispatchQueue.main.asyncAfter(deadline: .now() + Self.tapReleaseDelay) { [weak self] in
				self?.sendEnded(touches, with: event)
			}
			return false
		}
		if landingHold != nil {
			let movedOff = touches.contains { touch in
				guard let start = heldStart[touch] else { return false }
				let p = touch.location(in: self)
				return hypot(p.x - start.x, p.y - start.y) > Self.landingHoldSlop
			}
			if ends || movedOff {
				releaseHeldLandings()
			} else {
				return false
			}
		}
		return true
	}

	private func endGestureSuppressionIfLifted() {
		if touchDictionary.isEmpty {
			gestureSuppressed = false
		}
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		let touches = palmFiltered(touches)
		guard !touches.isEmpty else { return }

		if touchDictionary.count == 1,
		   secondFingerTouch == nil {
			secondFingerTouch = Array(touches).first!
		}

		for touch in touches {
			touchDictionary[touch] = touch.location(in: self)
		}

		if state != .editingGamepad {
			forwardBegan(touches, with: event)
		}

		if touchDictionary.count >= 3 {
			draggingMode = .threeFingers
			didBeginThreeFingerGesture?()
		} else if touchDictionary.count >= 2 {
			draggingMode = .twoFingers
			didBeginTwoFingerGesture?()
		 }

#if !targetEnvironment(macCatalyst)
		// iOS: snap the cursor to the steering finger as it lands. draggingMode
		// must be set first for the three-finger guard. No-op outside hover mode.
		forwardSteeringTouchPosition(from: touches)
#endif
	}

#if !targetEnvironment(macCatalyst)
	// Sole cursor driver during two-finger steering: forwards the steering
	// finger's window position. The steering finger is the tracked touch that
	// isn't secondFingerTouch, picked by min hashValue so the choice is stable
	// within a gesture (a simultaneous two-finger landing never sets
	// secondFingerTouch). Three-finger gestures don't move the cursor.
	private func forwardSteeringTouchPosition(from touches: Set<UITouch>) {
		guard state != .editingGamepad, draggingMode != .threeFingers, let window else {
			return
		}
		let steeringTouch = touchDictionary.keys
			.filter { $0 != secondFingerTouch }
			.min { $0.hashValue < $1.hashValue }
		guard let steeringTouch, touches.contains(steeringTouch) else {
			return
		}
		let p = steeringTouch.location(in: window)
		objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
	}
#endif

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		let touches = palmFiltered(touches)
		guard !touches.isEmpty else { return }
		if forwardsFollowUp(touches, ends: false) {
			sendMoved(touches, with: event)
		}

#if targetEnvironment(macCatalyst)
		// A Catalyst mouse drag arrives as a single touch. Route it through the
		// same bypass, since hover only fires with no button pressed.
		if state != .editingGamepad, touchDictionary.count == 1,
		   let touch = touches.first, let window {
			let p = touch.location(in: window)
			objc_ADBMouseMovedFromWindowPoint(p.x, p.y)
		}
#endif

#if !targetEnvironment(macCatalyst)
		// iOS: only the steering finger drives the cursor.
		forwardSteeringTouchPosition(from: touches)
#endif

		if let secondFingerTouch,
		   let prevSecondFingerPos = touchDictionary[secondFingerTouch] {
			let newSecondFingerPos = secondFingerTouch.location(in: self)
			let secondFingerTouchDelta = CGVector(
				dx: newSecondFingerPos.x - prevSecondFingerPos.x,
				dy: newSecondFingerPos.y - prevSecondFingerPos.y
			)
			if secondFingerTouchDelta != .zero {
				reportSecondFingerDragProgress?(secondFingerTouchDelta)
			}
		}

		if draggingMode != .none {
			var totalDeltaXUp: CGFloat = 0
			var totalDeltaXDown: CGFloat = 0
			var totalDeltaYUp: CGFloat = 0
			var totalDeltaYDown: CGFloat = 0

			for touch in touches {
				guard let previousPos = touchDictionary[touch] else {
					print("-- unexpected")
					continue
				}
				let newXPos = touch.location(in: self).x
				let deltaX = newXPos - previousPos.x
				if deltaX < 0 {
					totalDeltaXUp = min(deltaX, totalDeltaXUp)
				} else {
					totalDeltaXDown = max(deltaX, totalDeltaXDown)
				}

				let newYPos = touch.location(in: self).y
				let deltaY = newYPos - previousPos.y
				if deltaY < 0 {
					totalDeltaYUp = min(deltaY, totalDeltaYUp)
				} else {
					totalDeltaYDown = max(deltaY, totalDeltaYDown)
				}

				touchDictionary[touch] = .init(x: newXPos, y: newYPos)
			}
			
			let totalDeltaX = totalDeltaXUp + totalDeltaXDown
			let totalDeltaY = totalDeltaYUp + totalDeltaYDown

			switch draggingMode {
			case .twoFingers:
				reportTwoFingerDragProgress?(totalDeltaY)
			case .threeFingers:
				reportThreeFingerDragProgress?(.init(dx: totalDeltaX, dy: totalDeltaY))
			default:
				fatalError()
			}
		}
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		let touches = palmFiltered(touches)
		guard !touches.isEmpty else { return }
		if forwardsFollowUp(touches, ends: true, with: event) {
			sendEnded(touches, with: event)
		}

		for touch in touches {
			touchDictionary[touch] = nil
		}
		defer { endGestureSuppressionIfLifted() }

		if draggingMode == .twoFingers {
			let fingerRelease: TwoFingerGestureFingerRelease
			if touches.count > 1 || touchDictionary.isEmpty {
				fingerRelease = .both
			} else if touches.first == secondFingerTouch {
				fingerRelease = .secondFinger
			} else {
				fingerRelease = .firstFinger
			}
			didReleaseOneFingerDuringTwoFingerGesture?(fingerRelease)
		}

		if (secondFingerTouch != nil && touches.contains(secondFingerTouch!)) || touchDictionary.isEmpty {
			self.secondFingerTouch = nil
		}

		if touchDictionary.isEmpty {
			let draggingModeAtRelease = draggingMode
			draggingMode = .none
			switch draggingModeAtRelease {
			case .threeFingers:
				didReleaseThreeFingerGesture?()
			case .twoFingers:
				didReleaseTwoFingerGesture?()
			default: break
			}
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		let touches = palmFiltered(touches)
		guard !touches.isEmpty else { return }
		if forwardsFollowUp(touches, ends: true, with: event) {
			sendCancelled(touches, with: event)
		}

		for touch in touches {
			touchDictionary[touch] = nil
		}
		defer { endGestureSuppressionIfLifted() }
		if touchDictionary.count <= 1 {
			secondFingerTouch = nil
		}
		if touchDictionary.isEmpty {
			let wasThreeFingerDragging = draggingMode == .threeFingers
			draggingMode = .none
			if wasThreeFingerDragging {
				didReleaseThreeFingerGesture?()
			}
		}
	}

	func set(state: OverlayState) {
		let previousState = self.state
		self.state = state

		if previousState != .editingGamepad && state == .editingGamepad {
			UIView.animate(withDuration: 0.3) {
				self.backgroundColor = .darkGray.withAlphaComponent(0.8)
			}
		} else if previousState == .editingGamepad && state != .editingGamepad {
			UIView.animate(withDuration: 0.3) {
				self.backgroundColor = .darkGray.withAlphaComponent(0)
			}
		}
	}
}
