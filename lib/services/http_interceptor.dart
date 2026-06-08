// / lib/services/http_interceptor.dart

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:http/http.dart';

import 'auth_service.dart';
import 'session_service.dart';



class HttpInterceptor {

  static Future<Response> get(String url, {Map<String, String>? headers}) async {

    final defaultHeaders = await ApiService.getHeaders();

    final allHeaders = {...defaultHeaders, ...?headers};

    

    var response = await http.get(Uri.parse(url), headers: allHeaders);

    

    // Si token expiré, rafraîchir et réessayer

    if (response.statusCode == 401) {

      final refreshResult = await AuthService.refreshToken();

      if (refreshResult['success']) {

        final newHeaders = await ApiService.getHeaders();

        response = await http.get(Uri.parse(url), headers: newHeaders);

      } else {
        // Le token n'a pas pu être rafraîchi - la session est perdue
        // Déclencher la déconnexion
        await SessionService.endSession();
      }

    }

    

    return response;

  }

  

  static Future<Response> post(String url, {Map<String, String>? headers, Object? body}) async {

    final defaultHeaders = await ApiService.getHeaders();

    final allHeaders = {...defaultHeaders, ...?headers};

    

    var response = await http.post(

      Uri.parse(url),

      headers: allHeaders,

      body: json.encode(body),

    );

    

    // Si token expiré, rafraîchir et réessayer

    if (response.statusCode == 401) {

      final refreshResult = await AuthService.refreshToken();

      if (refreshResult['success']) {

        final newHeaders = await ApiService.getHeaders();

        response = await http.post(

          Uri.parse(url),

          headers: newHeaders,

          body: json.encode(body),

        );

      } else {
        // Le token n'a pas pu être rafraîchi - la session est perdue
        // Déclencher la déconnexion
        await SessionService.endSession();
      }

    }

    

    return response;

  }

  

  static Future<Response> put(String url, {Map<String, String>? headers, Object? body}) async {

    final defaultHeaders = await ApiService.getHeaders();

    final allHeaders = {...defaultHeaders, ...?headers};

    

    var response = await http.put(

      Uri.parse(url),

      headers: allHeaders,

      body: json.encode(body),

    );

    

    // Si token expiré, rafraîchir et réessayer

    if (response.statusCode == 401) {

      final refreshResult = await AuthService.refreshToken();

      if (refreshResult['success']) {

        final newHeaders = await ApiService.getHeaders();

        response = await http.put(

          Uri.parse(url),

          headers: newHeaders,

          body: json.encode(body),

        );

      } else {
        // Le token n'a pas pu être rafraîchi - la session est perdue
        // Déclencher la déconnexion
        await SessionService.endSession();
      }

    }

    

    return response;

  }

  

  static Future<Response> delete(String url, {Map<String, String>? headers}) async {

    final defaultHeaders = await ApiService.getHeaders();

    final allHeaders = {...defaultHeaders, ...?headers};

    

    var response = await http.delete(Uri.parse(url), headers: allHeaders);

    

    // Si token expiré, rafraîchir et réessayer

    if (response.statusCode == 401) {

      final refreshResult = await AuthService.refreshToken();

      if (refreshResult['success']) {

        final newHeaders = await ApiService.getHeaders();

        response = await http.delete(Uri.parse(url), headers: newHeaders);

      } else {
        // Le token n'a pas pu être rafraîchi - la session est perdue
        // Déclencher la déconnexion
        await SessionService.endSession();
      }

    }

    

    return response;

  }

}
