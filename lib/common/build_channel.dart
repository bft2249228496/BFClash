/// Required for release AOT. Both values must be explicit, including false.
/// The same constant that controls the banner is checked in the final binary.
const _product = bool.fromEnvironment('dart.vm.product');
const _environment = String.fromEnvironment(
  'APP_ENV',
  defaultValue: _product ? '' : 'pre',
);
const _beta = String.fromEnvironment(
  'APP_BETA',
  defaultValue: _product ? '' : 'true',
);

class _Channel {
  const _Channel(String env, String beta)
    : assert(
        !_product ||
            (env == 'stable' && beta == 'false') ||
            ((env == 'pre' || env == 'dev') && beta == 'true'),
        'Release requires explicit APP_ENV=stable and APP_BETA=false, '
        'or APP_ENV=pre/dev and APP_BETA=true',
      ),
      stamp = 'BFCLASH_CHANNEL_V1|$env|$beta|END';

  final String stamp;
}

const _channel = _Channel(_environment, _beta);

// Keep the complete stamp in the AOT payload rather than a detached sidecar.
@pragma('vm:never-inline')
String _readEnvironment(String stamp) => stamp.split('|')[1];

String compiledAppEnvironment() => _readEnvironment(_channel.stamp);
