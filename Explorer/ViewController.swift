//
//  ViewController.swift
//  Explorer
//
//  Created by Home on 7/16/18.
//  Copyright © 2018 Home. All rights reserved.
//

import UIKit
import CoreFoundation
import Foundation

class ViewController: UIViewController {
    @IBOutlet weak var username: UITextField!
    @IBOutlet weak var password: UITextField!
    @IBOutlet weak var password2: UITextField!
    var response = [Response]()
    var user = UserPreference.shared

    override func viewDidLoad() {
        super.viewDidLoad()

        // The password fields are left over from a check that no longer gates
        // anything: every call after login names the user by pid alone, so the
        // secret is asked for once and then never verified again. Hide them.
        password.isHidden = true
        password2.isHidden = true

//        user.saveUserInfo()
        _ = user.loadUserInfo() // check! if already stored profile
    }

    // A "presentation" segue asked for in viewDidLoad is thrown away, because
    // the view is not in the window yet. Ask once the screen is really up.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        guard !hasEntered else { return }
        if let pid = user.pid, pid > 0 { enter(pid: pid, name: user.name ?? "unknown") }
    }

    var hasEntered = false

    // One way in, so no path can quietly stop short of the map.
    func enter(pid: UInt, name: String) {
        guard !hasEntered else { return }
        hasEntered = true
        user.update(pid: pid, name: name)
        user.saveUserInfo()
        self.performSegue(withIdentifier: "SkipLogin", sender: self)
    }
    
    func selectUrlPath(act: UIAlertAction) {
        let alertController = UIAlertController(title: "Create new group", message: nil, preferredStyle: .alert)
        let confirmAction = UIAlertAction(title: "Done", style: .default) { (_) in
            if let txtField = alertController.textFields?.first, let text = txtField.text {//
//                self.addGroup(option: 11, group: text)   // update server
            }
        }
        let cancelAction = UIAlertAction(title: "Cancel", style: .cancel) { (_) in }
        alertController.addTextField { (textField) in
            textField.placeholder = "Tag"
        }
        alertController.addAction(confirmAction)
        alertController.addAction(cancelAction)
        
        self.present(alertController, animated: true, completion: nil)
    }

    @IBAction func SignUp(_ sender: UIButton) {
        let name = (username.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 3 else {
            self.showAlert(title: "Error", message: "Please enter a name of at least three letters !!!")
            return
        }

        // A name already known here resolves to its pid without asking the
        // server, which is what makes the password unnecessary rather than
        // merely hidden. An unknown name still has to go and ask.
        let known = ReRegister(name: name)
        if known > 0 {
            enter(pid: known, name: name)
        } else {
            loginMessage(name: name)
        }
    }

    func showAlert(title: String, message: String, style: UIAlertController.Style = .alert) {
        let alertController = UIAlertController(title: title, message: message, preferredStyle: style)
        let action = UIAlertAction(title: title, style: .default) { (action) in
            self.dismiss(animated: true, completion: nil)
        }
        alertController.addAction(action)
        self.present(alertController, animated: true, completion: nil)
    }

    @IBAction func Cancel(_ sender: UIButton) {
        exit(0)
    }

    func loginMessage(name: String) {
        let url = URL(string: user.url + "/" + "login.php")
        var urlrequest = URLRequest(url: url!)
        urlrequest.httpMethod = "POST"

        let postString = String("name="+name+"&pswd=&option=0")
        urlrequest.httpBody = postString.data(using: .utf8, allowLossyConversion: true)
        URLSession.shared.dataTask(with: urlrequest, completionHandler: { (data, response, error) in

            // Every way out of here ends on the main queue saying something.
            // The old version printed to a console the phone cannot show and
            // left the button looking broken.
            func fail(_ why: String) {
                DispatchQueue.main.async {
                    self.showAlert(title: "Cannot sign in", message: why + "\n\nKnown names: gra, namrah, ahsan, erfa, gra1, asif, yasin, shan, saeed, samar, gra2")
                }
            }

            if let error = error { fail("The server could not be reached.\n\(error.localizedDescription)"); return }
            guard let data = data else { fail("The server sent nothing back."); return }

            do {
                let decoded = try JSONDecoder().decode(Response.self, from: data)
                self.response = [decoded]
                DispatchQueue.main.async { self.CloseUp(name: name) }
            }
            catch {
                fail("The server's answer could not be read.\n\(error.localizedDescription)")
            }
        }).resume()
    }

    func CloseUp(name: String) {
        let result = Int(response[0].success)
        if  result >= 0 {
            var pid = UInt(result)
            if pid==0 { pid = ReRegister(name: name) }
            if pid == 0 {
                showAlert(title: "Cannot sign in", message: "The server does not know the name \"\(name)\".\n\nKnown names: gra, namrah, ahsan, erfa, gra1, asif, yasin, shan, saeed, samar, gra2")
                return
            }
            enter(pid: pid, name: name)
        }
        else {
            ErrorRegistration(msg: response[0].message)
        }
    }

    func ErrorRegistration(msg: String) {
        let alert = UIAlertController(title: "Error Registration", message: msg, preferredStyle: UIAlertController.Style.alert)
        alert.addAction(UIAlertAction(title: "OK", style: UIAlertAction.Style.default, handler: nil))
        self.present(alert, animated: true, completion: nil)
    }
    
    func ReRegister(name: String) -> UInt {
//        let existingUsers:[String] = ["unknown", "gra", "shan", "ahsan", "saeed", "gra1", "namrah", "asif", "khalid", "qamar", "erfa", "invalid"]
        let existingUsers:[String] = ["unknown", "gra", "namrah", "ahsan", "erfa", "gra1", "asif", "yasin", "shan", "saeed", "samar", "gra2"]
//        let existingUsers1:[String] = ["unknown", "Allah-o-Akbar", "gra", "asif", "ahsan", "gra1", "invalid"]
//        if user.url.contains("morningwalk") {
            let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            for i in 1..<existingUsers.count {
                if existingUsers[i].lowercased() == wanted {
                    return UInt(i)
                }
            }
/*        } else {
            for i in 1..<existingUsers1.count {
                if existingUsers1[i].contains(name) && name.contains(existingUsers1[i]) {
                    return UInt(i)
                }
            }
        }
*/        return 0;
    }
}
