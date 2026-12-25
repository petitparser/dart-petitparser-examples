import 'dart:convert';
import 'dart:io';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/lisp.dart';

/// Read, evaluate, print loop.
void evalInteractive(
  Parser<List<Object?>> parser,
  Environment env,
  Stream<String> input,
  IOSink output,
  IOSink error,
) {
  output.write('>> ');
  input.listen((line) {
    try {
      output.writeln('=> ${evalString(parser, env, line)}');
    } on ParserException catch (exception) {
      error.writeln('Parser error: $exception');
    } on ArgumentError catch (exception) {
      error.writeln('Argument error: ${exception.message ?? exception}');
    } on StateError catch (exception) {
      error.writeln('State error: ${exception.message}');
    } on FormatException catch (exception) {
      error.writeln('Format error: ${exception.message}');
    } on Exception catch (exception) {
      error.writeln(exception.toString());
    } on Error catch (errorObject) {
      error.writeln(errorObject.toString());
    }
    output.write('>> ');
  });
}

/// Entry point for the command line interpreter.
void main(List<String> arguments) {
  // default options
  var standardLibrary = true;
  var interactiveMode = false;
  final files = <File>[];

  // parse arguments
  for (final option in arguments) {
    if (option.startsWith('-') && files.isEmpty) {
      if (option == '-n') {
        standardLibrary = false;
      } else if (option == '-i') {
        interactiveMode = true;
      } else if (option == '-?') {
        stdout.writeln('${Platform.executable} lisp.dart -n -i [files]');
        stdout.writeln(' -i enforces the interactive mode');
        stdout.writeln(' -n does not load the standard library');
        exit(0);
      } else {
        stdout.writeln('Unknown option: $option');
        exit(1);
      }
    } else {
      final file = File(option);
      if (file.existsSync()) {
        files.add(file);
      } else {
        stdout.writeln('File not found: $option');
        exit(2);
      }
    }
  }

  // evaluation context
  Environment environment = NativeEnvironment();

  // add additional primitives
  environment.define(
    Name('exit'),
    (Environment env, Cons? args) => exit(args == null ? 0 : args.head as int),
  );
  environment.define(
    Name('sleep'),
    (Environment env, Cons? args) =>
        sleep(Duration(milliseconds: (args as Cons).head as int)),
  );

  // process standard library
  if (standardLibrary) {
    environment = StandardEnvironment(environment);
  }

  // create empty context
  environment = environment.create();

  // process files given as argument
  for (final file in files) {
    evalString(lispParser, environment, file.readAsStringSync());
  }

  // process console input
  if (interactiveMode || files.isEmpty) {
    final input = stdin
        .transform(systemEncoding.decoder)
        .transform(const LineSplitter());
    evalInteractive(lispParser, environment, input, stdout, stderr);
  }
}
