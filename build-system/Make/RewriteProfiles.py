import argparse
import json
import os
import plistlib
import shutil
import sys
import tempfile

from BuildEnvironment import run_executable_with_output
import GenerateProfiles


PROFILE_SUFFIX_BY_NAME = {
    'Telegram.mobileprovision': '',
    'Share.mobileprovision': '.Share',
    'NotificationContent.mobileprovision': '.NotificationContent',
    'NotificationService.mobileprovision': '.NotificationService',
    'Intents.mobileprovision': '.SiriIntents',
    'WatchApp.mobileprovision': '.watchkitapp',
    'WatchExtension.mobileprovision': '.watchkitapp.watchkitextension',
    'Widget.mobileprovision': '.Widget',
    'BroadcastUpload.mobileprovision': '.BroadcastUpload',
    'WidgetRuntime.mobileprovision': '.WidgetRuntime',
}


def replace_bundle_id(value, old_bundle_id, new_bundle_id):
    if isinstance(value, str):
        return value.replace(old_bundle_id, new_bundle_id)
    if isinstance(value, list):
        return [replace_bundle_id(item, old_bundle_id, new_bundle_id) for item in value]
    if isinstance(value, dict):
        return {key: replace_bundle_id(item, old_bundle_id, new_bundle_id) for key, item in value.items()}
    return value


def rewrite_profile(source, destination, file_name, team_id, bundle_id, certificate_data, signing_identity, keychain_name):
    parsed_plist = run_executable_with_output('security', arguments=['cms', '-D', '-i', source], check_result=True)
    parsed_plist_dict = plistlib.loads(parsed_plist.encode('utf-8'))

    suffix = PROFILE_SUFFIX_BY_NAME.get(file_name)
    if suffix is None:
        print('Skipping unknown provisioning profile {}'.format(file_name))
        return False

    entitlements = parsed_plist_dict.get('Entitlements', {})
    app_id = entitlements.get('application-identifier', '')
    prefix = team_id + '.'
    if not app_id.startswith(prefix):
        print('Profile {} has unexpected application-identifier {}'.format(file_name, app_id))
        sys.exit(1)

    rest = app_id[len(prefix):]
    if suffix:
        if not rest.endswith(suffix):
            print('Profile {} application-identifier {} does not end with expected suffix {}'.format(file_name, app_id, suffix))
            sys.exit(1)
        old_bundle_id = rest[:-len(suffix)]
    else:
        old_bundle_id = rest

    new_entitlements = replace_bundle_id(entitlements, old_bundle_id, bundle_id)
    expected_app_id = team_id + '.' + bundle_id + suffix
    if new_entitlements.get('application-identifier') != expected_app_id:
        print('Profile {} failed verification: expected application-identifier {}, got {}'.format(file_name, expected_app_id, new_entitlements.get('application-identifier')))
        sys.exit(1)
    app_groups = new_entitlements.get('com.apple.security.application-groups')
    if app_groups is not None:
        expected_group = 'group.' + bundle_id
        if not isinstance(app_groups, list) or any(not isinstance(group, str) or not group.startswith(expected_group) for group in app_groups):
            print('Profile {} failed verification: unexpected app groups {} (expected {})'.format(file_name, app_groups, expected_group))
            sys.exit(1)

    parsed_plist_dict['Entitlements'] = new_entitlements
    if 'Name' in parsed_plist_dict:
        parsed_plist_dict['Name'] = replace_bundle_id(parsed_plist_dict['Name'], old_bundle_id, bundle_id)

    parsed_plist_file = tempfile.mktemp()
    with open(parsed_plist_file, 'wb') as file:
        plistlib.dump(parsed_plist_dict, file)

    while True:
        result = run_executable_with_output('plutil', arguments=['-remove', 'DeveloperCertificates.0', parsed_plist_file], check_result=False)
        if result is None or 'Could not' in str(result) or result == '':
            check = run_executable_with_output('plutil', arguments=['-extract', 'DeveloperCertificates.0', 'raw', parsed_plist_file], check_result=False)
            if check is None or 'Could not' in str(check):
                break

    run_executable_with_output('plutil', arguments=['-insert', 'DeveloperCertificates.0', '-data', certificate_data, parsed_plist_file])
    run_executable_with_output('plutil', arguments=['-remove', 'DER-Encoded-Profile', parsed_plist_file])
    run_executable_with_output('security', arguments=[
        'cms', '-S', '-k', keychain_name, '-N', signing_identity, '-i', parsed_plist_file, '-o', destination
    ], check_result=True)

    os.unlink(parsed_plist_file)
    print('Rewrote and verified {}: {} -> {} (application-identifier={}, app-groups={})'.format(file_name, old_bundle_id, bundle_id, expected_app_id, app_groups if app_groups is not None else []))
    return True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--profilesPath', required=True, type=str, help='Path to the directory containing provisioning profiles.')
    parser.add_argument('--certsPath', required=True, type=str, help='Path to the directory containing SelfSigned.p12 certificate.')
    parser.add_argument('--configurationPath', required=True, type=str, help='Path to the build configuration JSON file.')
    args = parser.parse_args()

    with open(args.configurationPath) as file:
        configuration = json.load(file)
    team_id = configuration['team_id']
    bundle_id = configuration['bundle_id']

    p12_path = os.path.join(args.certsPath, 'SelfSigned.p12')
    if not os.path.exists(p12_path):
        print('{} does not exist'.format(p12_path))
        sys.exit(1)

    p12_password = ''
    certificate_data = GenerateProfiles.get_certificate_base64_from_p12(p12_path, p12_password)
    signing_identity = GenerateProfiles.get_signing_identity_from_p12(p12_path, p12_password)
    if not signing_identity:
        print('Could not extract signing identity from {}'.format(p12_path))
        sys.exit(1)

    output_dir = tempfile.mkdtemp()
    keychain_name = GenerateProfiles.setup_temp_keychain(p12_path, p12_password)
    try:
        for file_name in sorted(os.listdir(args.profilesPath)):
            if not file_name.endswith('.mobileprovision'):
                continue
            source = os.path.join(args.profilesPath, file_name)
            destination = os.path.join(output_dir, file_name)
            if rewrite_profile(
                source=source,
                destination=destination,
                file_name=file_name,
                team_id=team_id,
                bundle_id=bundle_id,
                certificate_data=certificate_data,
                signing_identity=signing_identity,
                keychain_name=keychain_name
            ):
                os.replace(destination, source)
    finally:
        GenerateProfiles.cleanup_temp_keychain(keychain_name)
        shutil.rmtree(output_dir, ignore_errors=True)


if __name__ == '__main__':
    main()
