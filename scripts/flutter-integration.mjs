import {runFlutter} from './flutter.mjs';
import {fileURLToPath} from 'node:url';
const root=fileURLToPath(new URL('../',import.meta.url));
const file=process.argv[2]??'integration_test/server_connection_test.dart';
runFlutter(['test',file,'-d','windows',`--dart-define=QA_REPO=${root}`]);
