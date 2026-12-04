library graphene_server;

import 'dart:io';
import 'dart:typed_data';
import 'package:bson/bson.dart';
import 'package:mimalo/mimalo.dart';

// Types

class GetResponse {
  GetResponse({
    required this.bytes,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String mimeType;
}

class GetHandler {
  GetHandler({
    required this.handler,
  });

  final Future<GetResponse> Function(
    Map<String, dynamic> arguments,
  ) handler;
}

class GrapheneQuery {
  GrapheneQuery({
    required this.resolver,
  });

  final Map<String, Future<dynamic> Function(
    Map<String, dynamic> arguments,
  )> resolver;
}

class GrapheneMutation {
  GrapheneMutation({
    required this.resolver,
  });

  final Map<String, Future<dynamic> Function(
    Map<String, dynamic> arguments,
  )> resolver;
}

class Redirect {
  Redirect({
    required this.mimeType,
    required this.url,
  });

  final String mimeType;
  final String url;
}

// Server

Future<void> startServer({
  required HttpServer server,
  required GetHandler getHandler,
  required GrapheneQuery query,
  required GrapheneMutation mutations,
  required Redirect? Function(
    Map<String, dynamic> path,
  ) redirectHandler,
  Map<String, dynamic>? isolateVariables,
}) async {
  // URL in which the server is running
  print(
    "http://${server.address.address}:${server.port}",
  );

  // Handle all incoming requests
  await server.forEach(
    (HttpRequest request) async {
      request.response.headers.set(
        'Access-Control-Allow-Origin',
        '*',
      );

      request.response.headers.set(
        'Access-Control-Allow-Methods',
        'POST, GET, OPTIONS',
      );

      request.response.headers.set(
        'Access-Control-Allow-Headers',
        'Origin, Content-Type, Accept, ngrok-skip-browser-warning',
      );

      request.response.headers.set(
        'Access-Control-Expose-Headers',
        'Content-Length',
      );

      // OPTIONS
      if (request.method == "OPTIONS") {
        request.response.statusCode =
            HttpStatus.ok;

        await request.response.close();
      }

      // GET
      else if (request.method == "GET") {
        try {
          if (request.requestedUri.path.startsWith(
            "/redirect",
          )) {
            Redirect? redirectResult =
                redirectHandler(
              request.requestedUri.queryParameters,
            );

            if (redirectResult != null) {
              request.response.statusCode =
                  HttpStatus
                      .movedTemporarily;

              request.response.headers.set(
                HttpHeaders.locationHeader,
                redirectResult.url,
              );

              request.response.headers.set(
                HttpHeaders.contentTypeHeader,
                redirectResult.mimeType,
              );

              await request.response.close();
            } else {
              request.response.statusCode =
                  HttpStatus.notFound;

              request.response.write(
                "Unable to handle redirect.",
              );

              await request.response.close();
            }
          } else {
            Map<String, dynamic> variables = {
              "path":
                  request.requestedUri.path,
            };

            if (isolateVariables != null) {
              variables.addAll(
                isolateVariables,
              );
            }

            GetResponse getResponse =
                await getHandler.handler(
              variables,
            );

            request.response.headers.set(
              'Content-Type',
              getResponse.mimeType.isEmpty
                  ? mimalo(
                      filePathOrExtension:
                          ".html",
                    )
                  : getResponse.mimeType,
            );

            request.response.add(
              getResponse.bytes,
            );

            await request.response.close();
          }
        } catch (err) {
          request.response.headers
              .contentType = ContentType.text;

          request.response.write(
            err.toString(),
          );

          await request.response.close();
        }
      }

      // GRAPHENE POST
      else if (
          request.requestedUri.path ==
                  "/graphene" &&
              request.method ==
                  "POST") {
        try {
          // Reconstruct request body
          final BytesBuilder builder =
              BytesBuilder();

          await for (var chunk in request) {
            builder.add(chunk);
          }

          Uint8List requestBody =
              builder.takeBytes();

          Map<String, dynamic>
              parsedRequest =
              BsonCodec.deserialize(
            BsonBinary.from(
              requestBody,
            ),
          );

          dynamic responseData;

          Map<String, dynamic> variables =
              Map<String, dynamic>.from(
            parsedRequest["variables"] ??
                {},
          );

          if (isolateVariables != null) {
            variables.addAll(
              isolateVariables,
            );
          }

          // QUERY
          if (parsedRequest["query"] !=
              null) {
            final resolver =
                query.resolver[
                    parsedRequest[
                        "query"]];

            if (resolver == null) {
              throw "Query '${parsedRequest["query"]}' not found";
            }

            responseData =
                await resolver(
              variables,
            );
          }

          // MUTATION
          else if (parsedRequest[
                  "mutation"] !=
              null) {
            final resolver =
                mutations.resolver[
                    parsedRequest[
                        "mutation"]];

            if (resolver == null) {
              throw "Mutation '${parsedRequest["mutation"]}' not found";
            }

            responseData =
                await resolver(
              variables,
            );
          }

          // INVALID REQUEST
          else {
            throw "No query or mutation found";
          }

          request.response.add(
            BsonCodec.serialize({
              "data":
                  responseData,
            }).byteList,
          );

          await request.response.close();
        } catch (
          err,
          stackTrace
        ) {
          print(err);
          print(stackTrace);

          Map<String, dynamic> error =
              {
            "error":
                err.toString(),
          };

          request.response.add(
            BsonCodec.serialize(
              error,
            ).byteList,
          );

          await request.response.close();
        }
      }

      // INVALID ROUTE
      else {
        Map<String, dynamic> error =
            {
          "error":
              "Invalid Request",
        };

        request.response.add(
          BsonCodec.serialize(
            error,
          ).byteList,
        );

        await request.response.close();
      }
    },
  );
}