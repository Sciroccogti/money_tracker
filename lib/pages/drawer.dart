/*
 * @file drawer.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 
 * @date 2022-08-11 12:15:41
 * @modified: 2022-08-11 12:16:03
 */

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:money_tracker/vars.dart';
import 'package:url_launcher/url_launcher.dart';

import 'accounts.dart';
import 'categories.dart';
import 'data.dart';
import 'recycle_bin.dart';

class MyDrawer extends StatelessWidget {
  const MyDrawer({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final List<Widget> aboutBoxChildren = <Widget>[
      const SizedBox(height: 24),
      RichText(
          text: TextSpan(
        children: <TextSpan>[
          const TextSpan(
              text: "GitHub: ",
              style: TextStyle(color: Colors.black, fontSize: 16)),
          TextSpan(
              text: "https://github.com/Sciroccogti/money_tracker",
              style: const TextStyle(
                color: Colors.blue,
                decoration: TextDecoration.underline,
                fontSize: 16,
              ),
              recognizer: TapGestureRecognizer()
                ..onTap = () async {
                  Uri url =
                      Uri.parse("https://github.com/Sciroccogti/money_tracker");
                  if (await canLaunchUrl(url)) {
                    await launchUrl(url);
                  } else {
                    throw "Could not launch $url";
                  }
                }),
        ],
      )),
    ];

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            // decoration: const BoxDecoration(
            //   color: Colors.white,
            // ),
            child: Text(
              appName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('账户'),
            onTap: () {
              final NavigatorState navigator = Navigator.of(context);
              navigator.pop();
              navigator.push(MaterialPageRoute<void>(
                builder: (_) => const AccountsPage(),
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('分类管理'),
            onTap: () {
              final NavigatorState navigator = Navigator.of(context);
              navigator.pop();
              navigator.push(MaterialPageRoute<void>(
                builder: (_) => const CategoriesPage(),
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('导出与恢复'),
            onTap: () {
              final NavigatorState navigator = Navigator.of(context);
              navigator.pop();
              navigator.push(MaterialPageRoute<void>(
                builder: (_) => const DataPage(),
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('回收站'),
            onTap: () {
              final NavigatorState navigator = Navigator.of(context);
              navigator.pop();
              navigator.push(MaterialPageRoute<void>(
                builder: (_) => const RecycleBinPage(),
              ));
            },
          ),
          const Divider(),
          AboutListTile(
            icon: const Icon(Icons.info),
            applicationIcon: const FlutterLogo(),
            // TODO: substitute
            applicationName: appName,
            applicationVersion: appVersion,
            applicationLegalese: 'By Sciroccogti & AnhaoROMA',
            aboutBoxChildren: aboutBoxChildren,
          ),
        ],
      ),
    );
  }
}
