import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'formatters.dart';

class ErrorHandler {
  static String userFriendlyError(dynamic error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'email-already-in-use':
          return 'This email is already registered. Try logging in instead.';
        case 'user-not-found':
          return 'No account found with this email address.';
        case 'wrong-password':
          return 'Incorrect password. Please try again.';
        case 'weak-password':
          return 'Password is too weak. Use at least 8 characters with uppercase, lowercase, and numbers.';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'invalid-credential':
          return 'Invalid login credentials. Please try again.';
        case 'user-disabled':
          return 'This account has been disabled. Contact support for help.';
        case 'account-exists-with-different-credential':
          return 'An account already exists with the same email using a different sign-in method.';
        case 'requires-recent-login':
          return 'Please log out and log back in to continue.';
        case 'network-request-failed':
          return 'Network error. Please check your internet connection.';
        case 'too-many-requests':
          return 'Too many attempts. Please wait a moment and try again.';
        case 'operation-not-allowed':
          return 'This sign-in method is not enabled. Contact support.';
        case 'invalid-action-code':
          return 'The reset link is invalid or expired.';
        default:
          return 'Authentication failed. Please try again.';
      }
    }

    if (error is SocketException || error is HttpException) {
      return 'Network error. Please check your internet connection.';
    }

    if (Formatters.isIndexError(error)) {
      return 'Setting up database indexes. This page will be ready in a minute.';
    }

    final String errorStr = error.toString();
    if (errorStr.contains('TimeoutException')) {
      return 'Network connection timed out. Please check your internet or Wi-Fi connection and try again.';
    }
    if (errorStr.contains('Permission denied') ||
        errorStr.contains('permission-denied')) {
      return "You don't have permission to do that in this workspace.";
    }

    if (errorStr.contains('not-found')) {
      return 'Data not found. It may have been deleted.';
    }

    return 'Something went wrong: ${errorStr.length > 50 ? errorStr.substring(0, 50) + "..." : errorStr}';
  }
}
