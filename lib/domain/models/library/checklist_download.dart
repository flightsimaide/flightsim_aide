import 'package:equatable/equatable.dart';

/// A file the in-app browser was asked to download.
class ChecklistDownload extends Equatable {
  /// Creates one.
  const ChecklistDownload({
    required this.url,
    this.userAgent = '',
    this.suggestedName = '',
    this.pageTitle = '',
  });

  /// Where the file is.
  final Uri url;

  /// What the browser calls itself; a site may refuse any other name.
  final String userAgent;

  /// The file name the browser proposes, or empty.
  final String suggestedName;

  /// The title of the page the download was started on, or empty.
  final String pageTitle;

  @override
  List<Object?> get props => [url, userAgent, suggestedName, pageTitle];
}
