/// Public extension point for rendering custom (or overridden) Form.io
/// components with [EngineFormRenderer].
///
/// A host app registers builders on the renderer via its `customComponents`
/// map. Each builder receives a [FormioFieldContext] — a small, stable surface
/// over the renderer's internal state — and returns a widget. The context lets
/// the builder read/write its own value, read or write any other path, show its
/// validation error, obtain a persistent controller/focus node, render child
/// components, delegate to a built-in builder, wrap itself in the standard
/// label/description/error chrome, or replace the form's Submit button with
/// its own actions.
///
/// This is the seam that keeps domain-specific widgets (file uploads, maps,
/// signature pads, …) OUT of the package: the package renders standard Form.io
/// components; anything bespoke is provided by the host at this boundary.
///
/// Example — provide a brand-new type:
/// ```dart
/// EngineFormRenderer(
///   form: form,
///   engine: engine,
///   customComponents: {
///     'geopoint': (ctx) => MyMapField(ctx),       // new type
///     'sites':    (ctx) => ctx.builtin('select'), // reuse a built-in
///     'select':   (ctx) => MyBrandedSelect(ctx),  // override a built-in
///   },
/// );
/// ```
library;

import 'package:flutter/widgets.dart';

import '../core/form_logic_engine.dart';
import 'form_theme.dart';

/// A builder for a custom or overridden component type.
typedef FormioFieldBuilder = Widget Function(FormioFieldContext ctx);

/// The per-field context handed to a [FormioFieldBuilder].
///
/// Instances are created by [EngineFormRenderer] for the component being built;
/// host code never constructs one directly. All reads/writes go through the
/// live engine loop, so calling [setValue] triggers a recompute exactly as a
/// built-in field would.
class FormioFieldContext {
  FormioFieldContext({
    required this.context,
    required this.theme,
    required this.component,
    required this.path,
    required Map<String, dynamic> Function() data,
    required dynamic Function(String path) read,
    required void Function(String path, dynamic value, {bool immediate}) write,
    required FormLogicError? Function(String path) errorFor,
    required TextEditingController Function(String path) controllerFor,
    required FocusNode Function(String path) focusFor,
    required Widget Function(Map<String, dynamic> raw) renderChild,
    required Widget Function(String type) builtin,
    required Widget Function(Widget control, {bool showLabel}) chrome,
    required void Function(WidgetBuilder? actions) setActions,
    required void Function(WidgetBuilder actions) releaseActions,
    bool Function(Map<String, dynamic> raw)? hasErrorWithin,
  })  : _data = data,
        _read = read,
        _write = write,
        _errorFor = errorFor,
        _controllerFor = controllerFor,
        _focusFor = focusFor,
        _renderChild = renderChild,
        _builtin = builtin,
        _chrome = chrome,
        _setActions = setActions,
        _releaseActions = releaseActions,
        _hasErrorWithin = hasErrorWithin ?? _noErrors;

  /// The build context of the renderer.
  final BuildContext context;

  /// The active design tokens, so a custom widget can match the form's styling.
  final FormioTheme theme;

  /// The raw Form.io JSON for this component (all its properties).
  final Map<String, dynamic> component;

  /// The nested data path of this field, e.g. `incident.attachmentsIds` or
  /// `grid[0].amount`. Use it with [read] to address other fields relative to
  /// nowhere in particular — paths are absolute within the submission.
  final String path;

  final Map<String, dynamic> Function() _data;
  final dynamic Function(String path) _read;
  final void Function(String path, dynamic value, {bool immediate}) _write;
  final FormLogicError? Function(String path) _errorFor;
  final TextEditingController Function(String path) _controllerFor;
  final FocusNode Function(String path) _focusFor;
  final Widget Function(Map<String, dynamic> raw) _renderChild;
  final Widget Function(String type) _builtin;
  final Widget Function(Widget control, {bool showLabel}) _chrome;
  final void Function(WidgetBuilder? actions) _setActions;
  final void Function(WidgetBuilder actions) _releaseActions;
  final bool Function(Map<String, dynamic> raw) _hasErrorWithin;

  static bool _noErrors(Map<String, dynamic> raw) => false;

  /// This field's current value in the (post-engine) submission data.
  dynamic get value => _read(path);

  /// Write this field's value. Marks the field touched and recomputes. Pass
  /// `immediate: true` for discrete controls (a tap/selection) so the value
  /// shows at once; leave false (default) for rapid text input, which debounces.
  void setValue(dynamic value, {bool immediate = false}) =>
      _write(path, value, immediate: immediate);

  /// Read the value at any other absolute [otherPath] in the submission
  /// (list indices supported, e.g. `grid[0].amount`).
  dynamic read(String otherPath) => _read(otherPath);

  /// The whole current submission, for a component that persists the form
  /// itself. Read-only: change values through [setValue] or [write].
  Map<String, dynamic> get data => Map.unmodifiable(_data());

  /// Write [value] at any other absolute [otherPath] in the submission, for a
  /// component that also owns values outside its own key. Behaves like
  /// [setValue] for that path.
  void write(String otherPath, dynamic value, {bool immediate = false}) =>
      _write(otherPath, value, immediate: immediate);

  /// The validation error to display for this field, or null. Already gated by
  /// the renderer's touched/submitted policy, so you can render it directly.
  FormLogicError? get error => _errorFor(path);

  /// The validation error to display at any other absolute [otherPath], or
  /// null. Gated like [error].
  FormLogicError? errorAt(String otherPath) => _errorFor(otherPath);

  /// Whether [raw], one of [component]'s `components`, or anything nested in
  /// it shows a validation error. Gated like [error]/
  ///
  /// For a composite component that keeps some children off screen (collapsed
  /// or paged): their errors still block submit, so it can reveal the child
  /// that needs fixing. Walks the subtree the way [child] renders it, so it
  /// agrees with what the children show. A context built without a renderer,
  /// as in a test, reports none.
  bool hasErrorWithin(Map<String, dynamic> raw) => _hasErrorWithin(raw);

  /// A persistent [TextEditingController] keyed by this field's path. Survives
  /// rebuilds; disposed by the renderer.
  TextEditingController controller() => _controllerFor(path);

  /// A persistent [FocusNode] keyed by this field's path. The renderer
  /// recomputes on blur.
  FocusNode focusNode() => _focusFor(path);

  /// Render a sub-component (from [component]'s `components`) under this
  /// field's path. Use for composite custom components.
  Widget child(Map<String, dynamic> raw) => _renderChild(raw);

  /// Render this component as if it were the given built-in [type] (e.g.
  /// `'select'`), returning the package's default widget for it — including its
  /// standard chrome. Handy for aliasing a domain type to a built-in.
  Widget builtin(String type) => _builtin(type);

  /// Wrap [control] in the standard field chrome (label, description, and inline
  /// error) that built-in fields use. Opt-in: custom builders own their layout
  /// by default and call this only if they want the stock look.
  Widget chrome(Widget control, {bool showLabel = true}) =>
      _chrome(control, showLabel: showLabel);

  /// Shows [actions] in place of the form's Submit button, for a component
  /// that drives the form itself, such as a wizard with its own Next button.
  /// Pass null to give the button back, and call [releaseActions] when the
  /// component is disposed: the renderer cannot tell a component that left
  /// from one that is merely off screen. When several components claim the bar, the last
  /// one wins. [actions] is built in the renderer's context, outside the
  /// component's own subtree.
  void setActions(WidgetBuilder? actions) => _setActions(actions);

  /// Gives the Submit button back if [actions] still holds the bar. Call it
  /// from `dispose` with the builder passed to [setActions]: a component
  /// remounted at the same path claims the bar before the old one is
  /// disposed, and a plain `setActions(null)` would take the new claim away.
  void releaseActions(WidgetBuilder actions) => _releaseActions(actions);
}
