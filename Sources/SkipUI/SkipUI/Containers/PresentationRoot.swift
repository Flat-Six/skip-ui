// Copyright 2023–2026 Skip
// SPDX-License-Identifier: MPL-2.0
#if SKIP
import android.content.Context
import android.content.ContextWrapper
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import kotlin.math.abs

/// The root of a presentation, such as the root presentation or a sheet.
///
/// - Parameter followsWindow: Whether the presentation fills its activity's window, so that after a resize its bounds and
///     insets are the window's as the window manager has them — false for a sheet, which has bounds of its own.
/// - Parameter clearOfKeyboard: Whether the presentation's container already keeps it clear of the keyboard (Flat-Six
///     patch): Material's modal bottom sheet pads its content for the keyboard itself, so a root in one does not — it had,
///     and a form in a sheet stood shrunk by the keyboard twice, white from the row in use to the keyboard's top.
/// Where a presentation is as its views are placed (Flat-Six patch: IgnoresSafeAreaLayout) — its root's own layout
/// coordinates, read as each view in it is placed. The safe area a presentation gives its content is made from where the
/// presentation was when the content was composed, a frame before; a presentation in motion — a sheet or a full-screen
/// cover sliding up — is a frame's travel off that by the time its views are placed.
final class PresentationPlace {
    var coordinates: LayoutCoordinates? = nil
}

@Composable public func PresentationRoot(defaultColorScheme: ColorScheme? = nil, backgroundColor: Color? = nil, absoluteSystemBarEdges systemBarEdges: Edge.Set = .all, followsWindow: Bool = true, clearOfKeyboard: Bool = false, startsAsWindow: Bool = false, context: ComposeContext, content: @Composable (ComposeContext) -> Void) {
    launchUIApplicationActivity()

    let preferredColorScheme = rememberSaveable(stateSaver: context.stateSaver as! Saver<Preference<PreferredColorScheme>, Any>) { mutableStateOf(Preference<PreferredColorScheme>(key: PreferredColorSchemePreferenceKey.self)) }
    let preferredColorSchemeCollector = PreferenceCollector<PreferredColorScheme>(key: PreferredColorSchemePreferenceKey.self, state: preferredColorScheme)
    PreferenceValues.shared.collectPreferences([preferredColorSchemeCollector]) {
        let materialColorScheme = preferredColorScheme.value.reduced.colorScheme?.asMaterialTheme() ?? defaultColorScheme?.asMaterialTheme() ?? MaterialTheme.colorScheme
        MaterialTheme(colorScheme: materialColorScheme) {
            let presentationBounds = remember { mutableStateOf(Rect.Zero) }
            let presentationPlace = remember { PresentationPlace() }
            let density = LocalDensity.current
            let layoutDirection = LocalLayoutDirection.current
            // The side insets — a camera's cutout, a navigation bar on its side — are the safe area's, as the top and bottom
            // are, not padding: iOS runs a page's grounds and bars to the screen's edge under a phone's notch and keeps their
            // content clear of it. Skip padded the whole presentation in from them and painted the padding black, a black
            // strip down the cutout's side of every page in landscape (Flat-Six patch).
            // The ground behind the keyboard the page's, not black: Gboard leaves a cutout's side bare, a black strip beside
            // it in landscape where iOS's keyboard spans the screen (Flat-Six patch)
            // The keyboard's inset, read in this composition (Flat-Six patch): the root's padding and the safe area's keyboard
            // both from it, so the two move in one frame, and a reader's size and insets with them (SafeArea.keyboardPx,
            // GeometryReaderState) — imePadding() read the inset as the layout ran, a frame ahead of the safe area made in
            // composition: an opened Fold8 on its side added up a window 281 tall the frame its keyboard came in, under 600,
            // so no longer tablet-like, its form made anew and its field's focus lost, the keyboard gone again
            let keyboardPx = !clearOfKeyboard && systemBarEdges.contains(.bottom) ? WindowInsets.ime.getBottom(density) : 0
            // The window as the window manager has it, read again at each configuration (Flat-Six patch): for a
            // presentation filling it, its bounds and insets in the first frame of a resize (below)
            let configuration = LocalConfiguration.current
            let androidContext = LocalContext.current
            let window = followsWindow ? remember(configuration) { windowNow(androidContext) } : nil
            // A full-screen presentation is the window's size and place from its first composition (Flat-Six patch): it
            // waited to be placed before composing anything, and a sheet's content off the screen is not placed — so
            // its content was first composed as the sheet began to move, its whole first layout in the slide's first
            // frames (on Android emulators 370 to 505 ms after the sheet's window had composed: Kyle's recordings on the
            // Pixel 8a, 2026-11-24, the edit round page's slide starting on one frame held, then a jump). It is
            // composed at once from the window manager's bounds and insets, before the sheet moves
            let startWindow = startsAsWindow ? remember(configuration) { windowNow(androidContext) } : nil
            var rootModifier = Modifier
                .background(backgroundColor != nil ? androidx.compose.ui.graphics.Color.Transparent : Color.background.colorImpl())
                .fillMaxSize()
            if systemBarEdges.contains(.bottom) {
                rootModifier = rootModifier.padding(bottom: with(density) { keyboardPx.toDp() })
            }
            // Resolve adaptive colors under this presentation's preferred color scheme.
            rootModifier = rootModifier.background((backgroundColor ?? Color.background).colorImpl())
                .onGloballyPositionedInWindow {
                    presentationBounds.value = $0
                }
                .onGloballyPositioned { presentationPlace.coordinates = $0 }
            Box(modifier: rootModifier) {
                guard presentationBounds.value != Rect.Zero || startWindow != nil else {
                    return
                }
                // Cannot get accurate WindowInsets until we're in the content box
                var bounds = presentationBounds.value
                var insetTop = WindowInsets.safeDrawing.getTop(density)
                var insetBottom = WindowInsets.safeDrawing.getBottom(density)
                var insetLeft = WindowInsets.safeDrawing.getLeft(density, layoutDirection)
                var insetRight = WindowInsets.safeDrawing.getRight(density, layoutDirection)
                if bounds == Rect.Zero, let startWindow {
                    bounds = Rect(left: Float(0.0), top: Float(0.0), right: startWindow.widthPx, bottom: startWindow.heightPx - Float(keyboardPx))
                    insetTop = Int(startWindow.topPx)
                    insetBottom = max(Int(startWindow.bottomPx), keyboardPx)
                    insetLeft = Int(startWindow.leftPx)
                    insetRight = Int(startWindow.rightPx)
                }
                // The first frame of a resize — a turn, a fold — in the window it is drawn in (Flat-Six patch): the bounds
                // are learnt from the layout before, and the insets come as the views are laid out, a frame after this
                // composition, so the whole presentation was made for the old window first — a turned phone's portrait
                // bounds and insets in its landscape window, every view laid out from them wrong, then put right a frame
                // at a time. A presentation that filled the window (at its origin, its bounds unlike the window's now)
                // takes the window's bounds and insets from the window manager, which has them as the configuration changes
                if let window, bounds.left == Float(0.0) && bounds.top == Float(0.0) && (abs(bounds.width - window.widthPx) > Float(0.5) || abs(bounds.height + Float(keyboardPx) - window.heightPx) > Float(0.5)) {
                    bounds = Rect(left: Float(0.0), top: Float(0.0), right: window.widthPx, bottom: window.heightPx - Float(keyboardPx))
                    insetTop = Int(window.topPx)
                    insetBottom = max(Int(window.bottomPx), keyboardPx)
                    insetLeft = Int(window.leftPx)
                    insetRight = Int(window.rightPx)
                }
                if clearOfKeyboard {
                    // What is under the keyboard is not the presentation's (Flat-Six patch): its container keeps it clear
                    // of the keyboard — Material's modal sheet pads its content for it — so the bottom's inset is only what
                    // reaches above the keyboard's top, nothing while the keyboard is up. Taken again here, the keyboard's
                    // height came off twice, and where the window is short for the keyboard — a phone on its side, a sheet
                    // the screen's height less the keyboard — the content had no room at all and showed nothing
                    insetBottom = max(0, insetBottom - WindowInsets.ime.getBottom(density))
                }
                var (safeLeft, safeTop, safeRight, safeBottom) = bounds
                if systemBarEdges.contains(.top) {
                    safeTop += insetTop
                }
                if systemBarEdges.contains(.bottom) {
                    safeBottom -= max(0, insetBottom - keyboardPx)
                }
                let isRTL = layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
                if systemBarEdges.contains(isRTL ? Edge.Set.trailing : Edge.Set.leading) {
                    safeLeft += insetLeft
                }
                if systemBarEdges.contains(isRTL ? Edge.Set.leading : Edge.Set.trailing) {
                    safeRight -= insetRight
                }
                let safeBounds = Rect(left: safeLeft, top: safeTop, right: safeRight, bottom: safeBottom)
                // How far the keyboard reaches below the presentation (Flat-Six patch): the root's padding, as read above —
                // so the presentation's bounds, a layout behind as the keyboard moves, cancel from what a reader is told
                let safeArea = SafeArea(presentation: bounds, safe: safeBounds, absoluteSystemBars: systemBarEdges, keyboard: Float(keyboardPx))
                EnvironmentValues.shared.setValues {
                    // Detect whether the app is edge to edge mode based on whether it has a safe area at any edge
                    if $0._isEdgeToEdge == nil {
                        $0.set_isEdgeToEdge(safeBounds != bounds)
                    }
                    $0.set_safeArea(safeArea)
                    $0.set_layoutBoxPx(safeBounds)   // the content, padded by the safe area (Flat-Six patch: IgnoresSafeAreaLayout)
                    $0.set_presentationPlace(presentationPlace)   // where it is as its views are placed (Flat-Six patch)
                    $0.set_windowTopInsetPx(followsWindow ? Float(insetTop) : nil)   // (Flat-Six patch: Navigation's top bar)
                    // A presentation is a new layout root: scroll axes inherited from the presenting
                    // context (e.g. a sheet presented from a button inside a ScrollView) must not
                    // leak in. Otherwise expanding content in the presentation is sized with
                    // IntrinsicSize as if it were in the presenter's scroll direction, which crashes
                    // when that content contains a lazy container: intrinsic measurement of
                    // SubcomposeLayout-based components is unsupported in Compose
                    $0.set_layoutScrollAxes(Axis.Set(rawValue: 0))
                    $0.set_scrollAxes(Axis.Set(rawValue: 0))
                    return ComposeResult.ok
                } in: {
                    Box(modifier: Modifier.fillMaxSize().padding(safeArea), contentAlignment = androidx.compose.ui.Alignment.Center) {
                        content(context)
                    }
                }
            }
        }
    }
}

@Composable func launchUIApplicationActivity() {
    // Modern Skip projects will set the launch activity in Main.kt. This function exists for older projects
    var context: Context? = LocalContext.current
    var activity: ComponentActivity? = nil
    while context != nil {
        if let a = context as? ComponentActivity {
            activity = a
            break
        } else if let w = context as? ContextWrapper {
            context = w.baseContext
        } else {
            break
        }
    }
    if let activity {
        UIApplication.launch(activity)
    }
}

#endif
