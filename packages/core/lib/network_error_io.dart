import 'dart:io';

import 'package:http/http.dart' as http;

bool isTransportError(Object error) =>
    error is http.ClientException || error is SocketException;
